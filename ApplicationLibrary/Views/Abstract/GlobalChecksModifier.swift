import Libbox
import Library
import NetworkExtension
import Perception
import SwiftUI
#if os(macOS)
    import CoreLocation
#endif

#if os(macOS)
    @MainActor
    @Perceptible
    private final class WIFIStateLocationManager: NSObject, CLLocationManagerDelegate {
        @PerceptionIgnored private lazy var manager: CLLocationManager = {
            let manager = CLLocationManager()
            manager.delegate = self
            return manager
        }()

        var onAuthorizationGranted: (() -> Void)?
        private var pendingAuthorizationRequest = false

        func requestAuthorizationAndShowWarning() {
            let status = manager.authorizationStatus
            switch status {
            case .notDetermined:
                pendingAuthorizationRequest = true
                manager.requestAlwaysAuthorization()
            default:
                break
            }
        }

        nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
            Task { @MainActor in
                let status = manager.authorizationStatus
                guard self.pendingAuthorizationRequest, status != .notDetermined else { return }
                self.pendingAuthorizationRequest = false
                if status == .authorized || status == .authorizedAlways {
                    self.onAuthorizationGranted?()
                }
            }
        }
    }
#endif

@MainActor
public struct GlobalChecksModifier: ViewModifier {
    @EnvironmentModel private var environments: ExtensionEnvironments
    @Environment(\.importProfile) private var importProfile
    @Environment(\.importRemoteProfile) private var importRemoteProfile
    @Environment(\.selection) private var selection

    @State private var alert: AlertState?
    @State private var notStarted = false
    @Environment(\.openURL) private var openURL

    #if os(macOS)
        @StateModel private var wifiLocationManager = WIFIStateLocationManager()
    #endif

    public init() {}

    public func body(content: Content) -> some View {
        WithPerceptionTracking {
            contentView(content)
                .alert($alert)
                .onAppear {
                    handleImportProfile()
                    handleImportRemoteProfile()
                    #if os(macOS)
                        Task { @MainActor in await checkRootHelperPrompt() }
                    #endif
                }
                .onChangeCompat(of: importProfile.wrappedValue) { _ in
                    Task { @MainActor in handleImportProfile() }
                }
                .onChangeCompat(of: importRemoteProfile.wrappedValue) { _ in
                    Task { @MainActor in handleImportRemoteProfile() }
                }
                .task { [environments] in
                    for await _ in Perceptions({ environments.remoteControlAlert != nil }) {
                        guard let pending = environments.remoteControlAlert else { continue }
                        environments.remoteControlAlert = nil
                        alert = pending
                    }
                }
                .background {
                    if let profile = environments.extensionProfile {
                        ProfileStatusObserver(profile: profile, onChange: handleStatusChange)
                    }
                }
        }
    }

    private func contentView(_ content: Content) -> some View {
        #if os(macOS)
            content
                .onReceive(NotificationCenter.default.publisher(for: .extensionRequiresWIFIState)) { _ in
                    Task { @MainActor in handleWiFiStateNotification() }
                }
                .onReceive(NotificationCenter.default.publisher(for: .extensionRequiresHelperService)) { _ in
                    Task { @MainActor in handleHelperServiceNotification() }
                }
                .onReceive(NotificationCenter.default.publisher(for: .systemExtensionInstalled)) { _ in
                    Task { @MainActor in await checkRootHelperPrompt() }
                }
        #else
            content
        #endif
    }

    private func handleImportProfile() {
        guard let profile = importProfile.wrappedValue else { return }
        importProfile.wrappedValue = nil
        alert = AlertState(
            title: String(localized: "Import Profile"),
            message: String(localized: "Are you sure to import profile \(profile.name)?"),
            primaryButton: .default(String(localized: "Import")) { [weak environments, selection] in
                selection.wrappedValue = .dashboard
                Task {
                    do {
                        try await profile.importProfile()
                    } catch {
                        await MainActor.run {
                            alert = AlertState(action: "import profile", error: error)
                        }
                        return
                    }
                    environments?.profileUpdate.send()
                }
            },
            secondaryButton: .cancel()
        )
    }

    private func handleImportRemoteProfile() {
        guard let remoteProfile = importRemoteProfile.wrappedValue else { return }
        importRemoteProfile.wrappedValue = nil
        alert = AlertState(
            title: String(localized: "Import Remote Profile"),
            message: String(localized: "Are you sure to import remote profile \(remoteProfile.name)? You will connect to \(remoteProfile.host) to download the configuration."),
            primaryButton: .default(String(localized: "Import")) { [weak environments, selection] in
                selection.wrappedValue = .dashboard
                environments?.pendingImportRemoteProfile = ImportRemoteProfileRequest(name: remoteProfile.name, url: remoteProfile.url)
            },
            secondaryButton: .cancel()
        )
    }

    private func handleStatusChange(_ status: NEVPNStatus?) {
        Task { @MainActor in
            guard let status else { return }
            switch status {
            case .connected:
                notStarted = false
                await checkDeprecatedNotes()
            case .connecting:
                notStarted = true
            case .disconnected:
                if #available(iOS 16.0, macOS 13.0, tvOS 17.0, *) {
                    if notStarted, let profile = environments.extensionProfile {
                        await checkLastDisconnectError(profile: profile)
                    }
                }
                notStarted = false
            default:
                break
            }
        }
    }

    @available(iOS 16.0, macOS 13.0, tvOS 17.0, *)
    private nonisolated func checkLastDisconnectError(profile: ExtensionProfile) async {
        if let alertState = await profile.checkLastDisconnectError() {
            try? await profile.stop()
            await MainActor.run {
                alert = alertState
            }
        }
    }

    private nonisolated func checkDeprecatedNotes() async {
        let disableWarnings = await SharedPreferences.disableDeprecatedWarnings.get()
        guard !disableWarnings, let reports = try? LibboxNewStandaloneCommandClient()!.getDeprecatedNotes() else { return }
        if reports.hasNext() {
            await MainActor.run {
                showNextDeprecatedNote(reports)
            }
        }
    }

    private func showNextDeprecatedNote(_ reports: any LibboxDeprecatedNoteIteratorProtocol) {
        guard reports.hasNext() else { return }

        let report = reports.next()!
        let continueChain: () -> Void = {
            Task.detached {
                try? await Task.sleep(nanoseconds: 300 * NSEC_PER_MSEC)
                await MainActor.run {
                    showNextDeprecatedNote(reports)
                }
            }
        }

        #if os(tvOS)
            var state = AlertState(
                title: String(localized: "Deprecated Warning"),
                message: report.message(),
                dismissButton: .cancel(String(localized: "Ok"))
            )
            state.onDismiss = continueChain
            alert = state
        #else
            if report.migrationLink.isEmpty {
                var state = AlertState(
                    title: String(localized: "Deprecated Warning"),
                    message: report.message(),
                    dismissButton: .cancel(String(localized: "Ok"))
                )
                state.onDismiss = continueChain
                alert = state
            } else {
                alert = AlertState(
                    title: String(localized: "Deprecated Warning"),
                    message: report.message(),
                    primaryButton: .default(String(localized: "Documentation")) {
                        openURL(URL(string: report.migrationLink)!)
                    },
                    secondaryButton: .cancel(String(localized: "Ok")),
                    onDismiss: continueChain
                )
            }
        #endif
    }

    #if os(macOS)
        private func handleWiFiStateNotification() {
            guard Variant.useSystemExtension else { return }
            wifiLocationManager.onAuthorizationGranted = {
                alert = AlertState(
                    title: String(localized: "WiFi State Access"),
                    message: String(localized: "In the standalone version of SFM, reading WiFi state requires this app to be running. After you quit the SFM app, the sing-box service cannot continue to provide `wifi_ssid` and `wifi_bssid` routing rules.")
                )
            }
            wifiLocationManager.requestAuthorizationAndShowWarning()
        }

        private func checkRootHelperPrompt() async {
            guard Variant.useSystemExtension, await SharedPreferences.rootHelperPromptPending.get(), await SystemExtension.isInstalled() else { return }
            await SharedPreferences.rootHelperPromptPending.set(false)
            guard HelperServiceManager.rootHelperStatus != .enabled else { return }
            alert = AlertState(
                title: String(localized: "Install Helper Service"),
                message: String(localized: "The Helper Service provides process lookup, the Bridge outbound, and many other basic features."),
                primaryButton: .default(String(localized: "Install")) {
                    installRootHelper()
                },
                secondaryButton: .cancel(String(localized: "No, thanks"))
            )
        }

        private func installRootHelper() {
            do {
                try HelperServiceManager.registerRootHelper()
            } catch {
                if HelperServiceManager.rootHelperStatus == .requiresApproval {
                    HelperServiceManager.openApprovalSettings()
                } else {
                    alert = AlertState(action: "install helper service", error: error)
                }
            }
        }

        private func handleHelperServiceNotification() {
            guard Variant.useSystemExtension, HelperServiceManager.rootHelperStatus != .enabled else { return }
            alert = AlertState(
                title: String(localized: "Helper Service Required"),
                message: String(localized: "The sing-box service requires Helper Service to provide process lookup functionality, which supports `process_name` and `process_path` routing rules."),
                primaryButton: .default(String(localized: "App Settings")) {
                    NotificationCenter.default.post(name: .navigateToSettingsPage, object: SettingsPage.app)
                },
                secondaryButton: .cancel()
            )
        }
    #endif
}

@MainActor
private struct ProfileStatusObserver: View {
    let profile: ExtensionProfile
    let onChange: (NEVPNStatus?) -> Void

    var body: some View {
        WithPerceptionTracking {
            Color.clear
                .onChangeCompat(of: profile.status) { status in
                    onChange(status)
                }
        }
    }
}

public extension View {
    func globalChecks() -> some View {
        modifier(GlobalChecksModifier())
    }
}
