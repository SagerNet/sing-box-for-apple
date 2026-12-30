import Foundation
import Library
#if os(iOS) || os(tvOS)
    import UIKit
#elseif os(macOS)
    import AppKit
#endif

@MainActor
public enum ProfileUpdateTask {
    private static var timer: DispatchSourceTimer?
    private static var updateTask: Task<Void, Never>?
    private static var generation = 0
    private static var configVersion = 0
    private static var retryDates: [Int64: Date] = [:]
    #if os(iOS) || os(tvOS)
        private static var foregroundObserver: NSObjectProtocol?
    #elseif os(macOS)
        private static var wakeObserver: NSObjectProtocol?
    #endif

    public static func configure() async throws {
        #if os(iOS) || os(tvOS)
            if foregroundObserver == nil {
                foregroundObserver = NotificationCenter.default.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { _ in
                    Task { @MainActor in
                        await refresh()
                    }
                }
            }
        #elseif os(macOS)
            if wakeObserver == nil {
                wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { _ in
                    Task { @MainActor in
                        await refresh()
                    }
                }
            }
        #endif
        configVersion += 1
        retryDates.removeAll()
        try await reschedule()
    }

    private static func refresh() async {
        let currentGeneration = generation + 1
        do {
            try await reschedule()
        } catch {
            NSLog("configure profile update task failed: \(error.localizedDescription)")
            if currentGeneration == generation, updateTask == nil {
                scheduleTimer(at: Date(timeIntervalSinceNow: Profile.minAutoUpdateInterval))
            }
        }
    }

    private static func reschedule() async throws {
        generation += 1
        let currentGeneration = generation
        cancelTimer()
        if updateTask != nil {
            return
        }
        let profiles = try await ProfileManager.listAutoUpdateEnabled()
        let extensionProfileID = await extensionManagedProfileID()
        guard currentGeneration == generation, updateTask == nil else {
            return
        }
        let validIDs = Set(profiles.compactMap(\.id))
        retryDates = retryDates.filter { validIDs.contains($0.key) }
        if profiles.isEmpty {
            return
        }
        let fallbackInterval = max(
            profiles.map(\.autoUpdateIntervalOrDefault).min()!,
            Profile.minAutoUpdateInterval
        )
        let currentRetryDates = retryDates
        let nextDate = profiles.filter { it in
            it.id != extensionProfileID
        }.map { it in
            nextUpdateDate(it, retryDates: currentRetryDates)
        }.min() ?? Date(timeIntervalSinceNow: fallbackInterval)
        if nextDate <= .now {
            startUpdate()
        } else {
            scheduleTimer(at: nextDate)
        }
    }

    private static func scheduleTimer(at date: Date) {
        cancelTimer()
        generation += 1
        let timerGeneration = generation
        let newTimer = DispatchSource.makeTimerSource(queue: .main)
        newTimer.schedule(wallDeadline: .now() + max(0, date.timeIntervalSinceNow))
        newTimer.setEventHandler {
            MainActor.assumeIsolated {
                guard generation == timerGeneration else {
                    return
                }
                cancelTimer()
                startUpdate()
            }
        }
        newTimer.resume()
        timer = newTimer
    }

    private static func cancelTimer() {
        timer?.cancel()
        timer = nil
    }

    private static func startUpdate() {
        guard updateTask == nil else {
            return
        }
        cancelTimer()
        generation += 1
        let startedConfigVersion = configVersion
        let snapshotRetryDates = retryDates
        updateTask = Task {
            let result = await runUpdates(retryDates: snapshotRetryDates)
            updateTask = nil
            if let updates = result {
                if startedConfigVersion == configVersion {
                    for (profileID, retryDate) in updates {
                        if let retryDate {
                            retryDates[profileID] = retryDate
                        } else {
                            retryDates.removeValue(forKey: profileID)
                        }
                    }
                }
                await refresh()
            } else if startedConfigVersion != configVersion {
                await refresh()
            } else {
                scheduleTimer(at: Date(timeIntervalSinceNow: Profile.minAutoUpdateInterval))
            }
        }
    }

    private nonisolated static func nextUpdateDate(_ profile: Profile, retryDates: [Int64: Date]) -> Date {
        let due = (profile.lastUpdated ?? .distantPast).addingTimeInterval(profile.autoUpdateIntervalOrDefault)
        if let id = profile.id, let retryDate = retryDates[id], retryDate > due {
            return retryDate
        }
        return due
    }

    private nonisolated static func extensionManagedProfileID() async -> Int64? {
        #if os(iOS) || os(tvOS)
            if let extensionProfile = try? await ExtensionProfile.load(), await extensionProfile.status.isStarted {
                return await SharedPreferences.selectedProfileID.get()
            }
        #endif
        return nil
    }

    private nonisolated static func runUpdates(retryDates: [Int64: Date]) async -> [Int64: Date?]? {
        let profiles: [Profile]
        do {
            profiles = try await ProfileManager.listAutoUpdateEnabled()
        } catch {
            NSLog("profile update task failed: \(error.localizedDescription)")
            return nil
        }
        let extensionProfileID = await extensionManagedProfileID()
        var retryUpdates: [Int64: Date?] = [:]
        for profile in profiles {
            guard let profileID = profile.id, profileID != extensionProfileID else {
                continue
            }
            if nextUpdateDate(profile, retryDates: retryDates) > .now {
                continue
            }
            let profileName = profile.name
            do {
                try await profile.updateRemoteProfile()
                retryUpdates[profileID] = .some(nil)
                NSLog("Updated profile %@", profileName)
            } catch {
                retryUpdates[profileID] = Date(timeIntervalSinceNow: Profile.minAutoUpdateInterval)
                NSLog("Update profile %@ failed: %@", profileName, error.localizedDescription)
            }
        }
        return retryUpdates
    }
}
