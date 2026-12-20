#if os(macOS)
    import AppKit
    import Perception
    import ServiceManagement
    import SwiftUI

    struct SystemExtensionSection: View {
        var dashboard = false
        private let systemExtension = SystemExtension.shared

        var body: some View {
            WithPerceptionTracking {
                if dashboard, systemExtension.status == .notInstalled {
                    installButton("Install System Extension")
                } else {
                    Section("System Extension") {
                        switch systemExtension.status {
                        case .checking:
                            ProgressView()
                        case .notInstalled:
                            installButton("Install")
                        case .awaitingApproval:
                            FormButton(action: openApprovalSettings) {
                                Label("Open Settings", systemImage: "gear")
                            }
                        case .needsReboot:
                            Text("Need Reboot")
                        case .installed:
                            FormButton {
                                systemExtension.perform(.update)
                            } label: {
                                Label("Update", systemImage: "arrow.down.doc.fill")
                            }
                            .disabled(systemExtension.isBusy)
                            FormButton(role: .destructive) {
                                systemExtension.perform(.uninstall)
                            } label: {
                                Label("Uninstall", systemImage: "trash.fill").foregroundColor(.red)
                            }
                            .disabled(systemExtension.isBusy)
                        }
                    }
                }
            }
        }

        private func installButton(_ title: LocalizedStringKey) -> some View {
            FormButton {
                systemExtension.perform(.install)
            } label: {
                Label(title, systemImage: "lock.doc.fill")
            }
            .disabled(systemExtension.isBusy)
        }

        private func openApprovalSettings() {
            if #available(macOS 15, *) {
                SMAppService.openSystemSettingsLoginItems()
            } else if !NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security")!) {
                NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/System Settings.app"))
            }
        }
    }
#endif
