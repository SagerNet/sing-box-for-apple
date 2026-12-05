#if canImport(GhosttyTerminal) && os(iOS)
    import Foundation
    import Library
    import Perception
    import SwiftUI

    @MainActor
    @Perceptible
    final class TerminalSessionManager {
        struct ManagedSession: Identifiable {
            let id: UUID
            let presentedSession: TailscaleSSHPresentedSession
            let viewModel: TerminalWrapperViewModel
        }

        private(set) var sessions: [ManagedSession] = []
        var activeSessionID: UUID?
        @PerceptionIgnored var onDismissAll: (() -> Void)?

        @PerceptionIgnored private var pendingSessions: [UUID: Task<Void, Never>] = [:]
        @PerceptionIgnored private var cleanExitObservations: [UUID: Task<Void, Error>] = [:]

        var activeSession: ManagedSession? {
            sessions.first { $0.id == activeSessionID }
        }

        var activeDisplayTitle: String {
            guard let active = activeSession else { return "" }
            return TerminalSessionContentView.displayTitle(
                phase: active.viewModel.phase,
                extrasTitle: active.viewModel.extras.title,
                peerDisplayName: active.presentedSession.peerDisplayName
            )
        }

        func displayName(for session: ManagedSession) -> String {
            TerminalSessionContentView.displayTitle(
                phase: session.viewModel.phase,
                extrasTitle: session.viewModel.extras.title,
                peerDisplayName: session.presentedSession.peerDisplayName
            )
        }

        func addSession(from presented: TailscaleSSHPresentedSession) {
            guard pendingSessions[presented.id] == nil,
                  !sessions.contains(where: { $0.id == presented.id })
            else { return }
            pendingSessions[presented.id] = Task { [weak self] in
                await ImportedFontStore.shared.bootstrap()
                guard !Task.isCancelled, let self else { return }
                pendingSessions[presented.id] = nil
                let vm = TerminalWrapperViewModel()
                let managed = ManagedSession(
                    id: presented.id,
                    presentedSession: presented,
                    viewModel: vm
                )
                sessions.append(managed)
                activeSessionID = presented.id

                cleanExitObservations[presented.id] = Task { [weak self] in
                    for await exitedCleanly in Perceptions({ vm.phase == .finished(reason: .cleanExit) }) where exitedCleanly {
                        try await Task.sleep(nanoseconds: NSEC_PER_SEC)
                        self?.closeSession(id: presented.id)
                        return
                    }
                }

                await vm.start(presented)
            }
        }

        func closeSession(id: UUID) {
            pendingSessions.removeValue(forKey: id)?.cancel()
            guard let index = sessions.firstIndex(where: { $0.id == id }) else { return }
            let session = sessions[index]
            Task { await session.viewModel.disconnect() }
            cleanExitObservations.removeValue(forKey: id)?.cancel()
            sessions.remove(at: index)

            if activeSessionID == id {
                activeSessionID = sessions.last?.id
            }

            if sessions.isEmpty, pendingSessions.isEmpty {
                onDismissAll?()
            }
        }

        func disconnectAll() {
            for task in pendingSessions.values {
                task.cancel()
            }
            pendingSessions.removeAll()
            for session in sessions {
                Task { await session.viewModel.disconnect() }
            }
            for observation in cleanExitObservations.values {
                observation.cancel()
            }
            cleanExitObservations.removeAll()
            sessions.removeAll()
        }

        func switchTo(id: UUID) {
            guard sessions.contains(where: { $0.id == id }) else { return }
            activeSessionID = id
        }

        func createDuplicateSession() {
            guard let active = activeSession else { return }
            let src = active.presentedSession
            let newSession = TailscaleSSHPresentedSession(
                endpointTag: src.endpointTag,
                peerDisplayName: src.peerDisplayName,
                peerAddress: src.peerAddress,
                username: src.username,
                terminalType: src.terminalType,
                hostKeys: src.hostKeys,
                forwardAgent: src.forwardAgent
            )
            addSession(from: newSession)
        }

        func addSessionFromPeer(_ peer: TailscaleSSHPeerEntry) {
            Task {
                let session = await peer.createSession()
                addSession(from: session)
            }
        }
    }
#endif
