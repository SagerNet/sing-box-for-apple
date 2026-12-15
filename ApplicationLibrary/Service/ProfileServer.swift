import Foundation
import Libbox
import Library
import Network
#if canImport(UIKit)
    import UIKit
#endif

public class ProfileServer {
    private var listener: NWListener

    @available(iOS 16.0, macOS 13.0, *)
    public init() throws {
        listener = try NWListener(using: .applicationService)
        listener.service = NWListener.Service(applicationService: "sing-box:profile")
        listener.newConnectionHandler = { connection in
            connection.stateUpdateHandler = { state in
                if state == .ready {
                    Task.detached {
                        try await Task.sleep(nanoseconds: NSEC_PER_MSEC * 100)
                        await ProfileConnection(connection).process()
                    }
                }
            }
            connection.start(queue: .global())
        }
    }

    public func start() {
        listener.start(queue: .global())
    }

    public func cancel() {
        listener.cancel()
    }

    class ProfileConnection {
        private let connection: NWSocket
        #if os(iOS)
            private var backgroundTaskID: UIBackgroundTaskIdentifier = .invalid
        #endif

        init(_ connection: NWConnection) {
            self.connection = NWSocket(connection)
        }

        func process() async {
            #if os(iOS)
                beginBackgroundTask()
                defer {
                    endBackgroundTask()
                }
            #endif
            do {
                try await writeProfilePreviewList()
            } catch {
                NSLog("profile server: write profile list: \(error.localizedDescription)")
                await writeError(error.localizedDescription)
                return
            }
            do {
                while true {
                    let message = try await connection.read()
                    try await processMessage(message)
                }
            } catch {
                NSLog("profile server: process connection: \(error.localizedDescription)")
                await writeError(error.localizedDescription)
            }
        }

        #if os(iOS)
            private func beginBackgroundTask() {
                backgroundTaskID = UIApplication.shared.beginBackgroundTask { [weak self] in
                    NSLog("profile server: background task expiring, cleaning up connection")
                    self?.connection.cancel()
                    self?.endBackgroundTask()
                }
                if backgroundTaskID != .invalid {
                    NSLog("profile server: background task started")
                }
            }

            private func endBackgroundTask() {
                guard backgroundTaskID != .invalid else { return }
                NSLog("profile server: background task ended")
                UIApplication.shared.endBackgroundTask(backgroundTaskID)
                backgroundTaskID = .invalid
            }
        #endif

        private func processMessage(_ data: Data) async throws {
            if data.isEmpty {
                return
            }
            let messageType = Int(data[0])
            switch messageType {
            case MessageTypeProfileContentRequest:
                try await processProfileContentRequest(data)
            default:
                throw NSError(domain: "ProfileServer", code: 0, userInfo: [NSLocalizedDescriptionKey: String(localized: "Unexpected message type \(messageType)")])
            }
        }

        private func processProfileContentRequest(_ data: Data) async throws {
            let request = try decodeProfileContentRequest(data)
            let profile = try await ProfileManager.get(request.profileID)
            guard let profile else {
                throw NSError(domain: "ProfileServer", code: 0, userInfo: [NSLocalizedDescriptionKey: String(localized: "Profile not found")])
            }
            let type: Int32
            switch profile.type {
            case .local:
                type = ProfileTypeLocal
            case .icloud:
                type = ProfileTypeiCloud
            case .remote:
                type = ProfileTypeRemote
            }
            let isRemote = profile.type == .remote
            let content = try ProfileContent(
                name: profile.name,
                type: type,
                config: profile.read(),
                remotePath: profile.type == .local ? "" : profile.remoteURL!,
                autoUpdate: isRemote && profile.autoUpdate,
                autoUpdateInterval: isRemote ? profile.autoUpdateInterval : 0,
                lastUpdated: isRemote ? profile.lastUpdated.map { Int64($0.timeIntervalSince1970) } ?? 0 : 0
            )
            try await connection.write(encodeProfileContent(content))
        }

        private func writeProfilePreviewList() async throws {
            let profiles = try await ProfileManager.list()
            let previews = profiles.map { profile in
                let type: Int32
                switch profile.type {
                case .local:
                    type = ProfileTypeLocal
                case .icloud:
                    type = ProfileTypeiCloud
                case .remote:
                    type = ProfileTypeRemote
                }
                return Libbox.ProfilePreview(profileID: profile.mustID, name: profile.name, type: type)
            }
            try await connection.write(encodeProfiles(previews))
        }

        private func writeError(_ message: String) async {
            try? await connection.write(encodeErrorMessage(ErrorMessage(message: message)))
        }
    }
}
