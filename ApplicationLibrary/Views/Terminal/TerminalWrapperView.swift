#if canImport(GhosttyTerminal) && os(macOS)
    import GhosttyTerminal
    import Library
    import Perception
    import SwiftUI

    @MainActor
    public struct TerminalWrapperView: View {
        private let presentedSession: TailscaleSSHPresentedSession
        @EnvironmentModel private var peerStore: TailscaleSSHPeerStore
        @Environment(\.openWindow) private var openWindow

        public init(_ presentedSession: TailscaleSSHPresentedSession) {
            self.presentedSession = presentedSession
        }

        public var body: some View {
            WithPerceptionTracking {
                TerminalSessionView(presentedSession)
                    .focusedSceneValue(\.newTerminalWindowAction, openDuplicateWindow)
                    .focusedSceneValue(\.openTerminalWindowAction) { [openWindow] newSession in
                        openWindow(value: newSession)
                    }
                    .focusedSceneValue(\.currentTerminalSession, presentedSession)
                    .focusedSceneValue(\.quickConnectPeers, peerStore.quickConnectPeers)
            }
        }

        private func openDuplicateWindow() {
            openWindow(value: TailscaleSSHPresentedSession(
                endpointTag: presentedSession.endpointTag,
                peerDisplayName: presentedSession.peerDisplayName,
                peerAddress: presentedSession.peerAddress,
                username: presentedSession.username,
                terminalType: presentedSession.terminalType,
                hostKeys: presentedSession.hostKeys,
                forwardAgent: presentedSession.forwardAgent
            ))
        }
    }

    @MainActor
    private struct TerminalSessionView: View {
        @StateModel private var viewModel = TerminalWrapperViewModel()
        @EnvironmentModel private var tailscaleViewModel: TailscaleStatusViewModel
        private let presentedSession: TailscaleSSHPresentedSession
        @Environment(\.dismiss) private var closeWindow
        @Environment(\.openURL) private var openURL

        init(_ presentedSession: TailscaleSSHPresentedSession) {
            self.presentedSession = presentedSession
        }

        var body: some View {
            WithPerceptionTracking {
                let stopped = tailscaleViewModel.endpoint(tag: presentedSession.endpointTag)?.backendState == "Stopped"
                TerminalSessionContentView(
                    viewModel: viewModel,
                    presentedSession: presentedSession,
                    onCloseSession: { closeWindow() }
                )
                .navigationTitle(displayedTitle)
                .onAppear {
                    viewModel.onWindowClose = { closeWindow() }
                    viewModel.extras.onOpenURL = { urlString, _ in
                        guard let url = URL(string: urlString) else { return }
                        openURL(url)
                    }
                }
                .task(id: stopped) {
                    if stopped {
                        closeWindow()
                    } else {
                        await viewModel.start(presentedSession)
                    }
                }
                .onDisappear {
                    Task { await viewModel.disconnect() }
                }
            }
        }

        private var displayedTitle: String {
            TerminalSessionContentView.displayTitle(
                phase: viewModel.phase,
                extrasTitle: viewModel.extras.title,
                peerDisplayName: presentedSession.peerDisplayName
            )
        }
    }
#endif
