#if canImport(GhosttyTerminal) && os(iOS)
    import GhosttyTerminal
    import Library
    import Perception
    import SwiftUI

    @MainActor
    struct TerminalSessionContainerView: View {
        @StateModel private var sessionManager = TerminalSessionManager()
        @EnvironmentModel private var tailscaleViewModel: TailscaleStatusViewModel
        private let initialSession: TailscaleSSHPresentedSession
        @Environment(\.dismiss) private var dismiss
        @Environment(\.openURL) private var openURL

        init(_ initialSession: TailscaleSSHPresentedSession) {
            self.initialSession = initialSession
        }

        var body: some View {
            WithPerceptionTracking {
                ZStack {
                    ForEach(sessionManager.sessions) { managed in
                        WithPerceptionTracking {
                            let isActive = managed.id == sessionManager.activeSessionID
                            TerminalSessionContentView(
                                viewModel: managed.viewModel,
                                presentedSession: managed.presentedSession,
                                isActive: isActive,
                                onCloseSession: { sessionManager.closeSession(id: managed.id) }
                            )
                            .opacity(isActive ? 1 : 0)
                            .zIndex(isActive ? 1 : 0)
                            .allowsHitTesting(isActive)
                            .onAppear {
                                setupCallbacks(for: managed)
                            }
                        }
                    }
                }
                .overlay {
                    if sessionManager.sessions.isEmpty {
                        ProgressView()
                    }
                }
                .navigationTitle(sessionManager.activeDisplayTitle)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button {
                            dismiss()
                        } label: {
                            Image(systemName: "chevron.backward")
                        }
                    }
                    ToolbarItem(placement: .primaryAction) {
                        TerminalSessionMenuButton(sessionManager: sessionManager)
                    }
                }
                .background(
                    Button(action: {
                        if let id = sessionManager.activeSessionID {
                            sessionManager.closeSession(id: id)
                        }
                    }) {}
                        .keyboardShortcut("w", modifiers: .command)
                        .opacity(0)
                        .frame(width: 0, height: 0)
                        .accessibilityHidden(true)
                )
                .background(
                    Button(action: {
                        sessionManager.createDuplicateSession()
                    }) {}
                        .keyboardShortcut("n", modifiers: .command)
                        .opacity(0)
                        .frame(width: 0, height: 0)
                        .accessibilityHidden(true)
                )
                .onAppear {
                    sessionManager.onDismissAll = { dismiss() }
                    sessionManager.addSession(from: initialSession)
                }
                .onChangeCompat(of: stoppedSessions) { ids in
                    for id in ids {
                        sessionManager.closeSession(id: id)
                    }
                }
                .onDisappear {
                    sessionManager.disconnectAll()
                }
            }
        }

        private var stoppedSessions: [UUID] {
            sessionManager.sessions.filter { session in
                tailscaleViewModel.endpoint(tag: session.presentedSession.endpointTag)?.backendState == "Stopped"
            }.map(\.id)
        }

        private func setupCallbacks(for managed: TerminalSessionManager.ManagedSession) {
            managed.viewModel.extras.onOpenURL = { urlString, _ in
                guard let url = URL(string: urlString) else { return }
                openURL(url)
            }
            #if !targetEnvironment(macCatalyst)
                managed.viewModel.extras.onCommandKey = { key in
                    switch key {
                    case "n":
                        sessionManager.createDuplicateSession()
                        return true
                    case "w":
                        sessionManager.closeSession(id: managed.id)
                        return true
                    default:
                        return false
                    }
                }
            #endif
        }
    }
#endif
