import ApplicationLibrary
import Library
import NetworkExtension
import Perception
import SwiftUI

@MainActor
@Perceptible
public final class MacApplicationState {
    fileprivate var showMenuBarExtra = false
    fileprivate var menuBarExtraSpeedMode = MenuBarExtraSpeedMode.enabled.rawValue
    fileprivate let environments = ExtensionEnvironments()
    @PerceptionIgnored fileprivate var statusBarController: StatusBarController?

    @PerceptionIgnored private var isInitialized = false

    func initialize() async {
        guard !isInitialized else { return }
        isInitialized = true
        showMenuBarExtra = await SharedPreferences.showMenuBarExtra.get()
        menuBarExtraSpeedMode = await SharedPreferences.menuBarExtraSpeedMode.get()
        statusBarController = StatusBarController(environments: environments)
        statusBarController?.updateVisibility(showMenuBarExtra)
        statusBarController?.updateSpeedMode(menuBarExtraSpeedMode)
    }
}

public struct MacApplication: Scene {
    @State private var isInitialized = false
    @Perception.Bindable private var applicationState: MacApplicationState
    @StateModel private var peerStore = TailscaleSSHPeerStore()
    @StateModel private var tailscaleViewModel = TailscaleStatusViewModel()
    @StateModel private var taildropSendManager = TaildropSendManager()
    @StateModel private var taildropInbox = TaildropInboxViewModel()
    @StateModel private var updateManager = UpdateManager()
    @State private var showUpdateCheckPrompt = false

    private let profileEditor: (Binding<String>, Bool) -> AnyView = { text, isEditable in
        AnyView(ProfileEditorWrapperView(text: text, isEditable: isEditable))
    }

    public init(applicationState: MacApplicationState) {
        self.applicationState = applicationState
    }

    public var body: some Scene {
        WithPerceptionTracking {
            Window("sing-box", id: "main", content: {
                MainView()
                    .onAppear {
                        Task {
                            await initialize()
                        }
                    }
                    .environment(\.showMenuBarExtra, $applicationState.showMenuBarExtra)
                    .environment(\.menuBarExtraSpeedMode, $applicationState.menuBarExtraSpeedMode)
                    .tailscaleStatusSubscription(tailscaleViewModel, environments: applicationState.environments, peerStore: peerStore)
                    .environmentModel(applicationState.environments)
                    .environmentModel(peerStore)
                    .environmentModel(tailscaleViewModel)
                    .environmentModel(taildropSendManager)
                    .environmentModel(taildropInbox)
                    .environmentModel(updateManager)
                    .alert(
                        "Check Update",
                        isPresented: $showUpdateCheckPrompt
                    ) {
                        Button("Ok") {
                            Task {
                                await SharedPreferences.updateCheckPrompted.set(true)
                                await SharedPreferences.checkUpdateEnabled.set(true)
                                await runAutomaticUpdateCheck()
                            }
                        }
                        Button("No, thanks", role: .cancel) {
                            Task {
                                await SharedPreferences.updateCheckPrompted.set(true)
                            }
                        }
                    } message: {
                        Text("Would you like to enable automatic update checking from **GitHub**?")
                    }
                    .sheet(isPresented: $updateManager.isUpdateSheetPresented, onDismiss: {
                        updateManager.dismissUpdateSheet()
                    }) {
                        UpdateSheet(updateManager: updateManager)
                            .environmentModel(applicationState.environments)
                    }
                    .onChangeCompat(of: applicationState.showMenuBarExtra) { newValue in
                        applicationState.statusBarController?.updateVisibility(newValue)
                        Task {
                            await SharedPreferences.showMenuBarExtra.set(newValue)
                        }
                    }
                    .onChangeCompat(of: applicationState.menuBarExtraSpeedMode) { newValue in
                        applicationState.statusBarController?.updateSpeedMode(newValue)
                        Task {
                            await SharedPreferences.menuBarExtraSpeedMode.set(newValue)
                        }
                    }
            })
            .windowResizability(.contentSize)
            .commands {
                if applicationState.showMenuBarExtra {
                    CommandGroup(replacing: .appTermination) {
                        Button("Quit sing-box") {
                            hide(closeApp: true)
                        }
                        .keyboardShortcut("q", modifiers: [.command])
                    }
                    CommandGroup(replacing: .saveItem) {
                        Button("Close") {
                            hide(closeApp: false)
                        }
                        .keyboardShortcut("w", modifiers: [.command])
                    }
                }
                SidebarCommands()
                CommandGroup(replacing: .appSettings) {
                    Button("Settings") {
                        applicationState.environments.openSettings.send()
                    }
                    .keyboardShortcut(",", modifiers: [.command])
                }
            }

            WindowGroup(for: EditProfileContentView.Context.self) { $context in
                EditProfileContentWindow(context: context)
                    .environment(\.profileEditor, profileEditor)
            }
            .windowResizability(.contentMinSize)
            .defaultSize(width: 700, height: 500)

            WindowGroup(for: TailscaleSSHPresentedSession.self) { $session in
                TailscaleSSHTerminalWindow(session: session)
                    .environmentModel(peerStore)
                    .environmentModel(tailscaleViewModel)
            }
            .defaultSize(width: 880, height: 560)
            .commands {
                TerminalCommands()
            }
        }
    }

    private func initialize() async {
        guard !isInitialized else { return }
        isInitialized = true

        if Variant.useSystemExtension {
            let shouldPresentCachedUpdate = await updateManager.loadCachedUpdate()
            let checkUpdateEnabled = await SharedPreferences.checkUpdateEnabled.get()
            let prompted = await SharedPreferences.updateCheckPrompted.get()
            if !prompted {
                showUpdateCheckPrompt = true
            } else if checkUpdateEnabled {
                if shouldPresentCachedUpdate {
                    await presentUpdateSheet()
                }
                Task {
                    await runAutomaticUpdateCheck()
                }
            }
        }
    }

    private func runAutomaticUpdateCheck() async {
        let shouldPresent = await updateManager.checkForUpdate(presentIfFound: true, showsAlertOnFailure: false)
        if shouldPresent {
            await presentUpdateSheet()
        }
    }

    private func presentUpdateSheet() async {
        guard updateManager.updateInfo != nil else { return }
        await openMainWindowIfNeeded()
        await updateManager.showUpdateSheet()
    }

    private func openMainWindowIfNeeded() async {
        let mainWindow = NSApp.windows.first(where: { $0.identifier?.rawValue == "main" })
        let shouldActivate = NSApp.activationPolicy() == .accessory || !(mainWindow?.isVisible ?? false) || !NSApp.isActive
        guard shouldActivate else { return }

        NSApp.setActivationPolicy(.regular)
        mainWindow?.makeKeyAndOrderFront(nil)
        if let dockApp = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first {
            dockApp.activate()
            try? await Task.sleep(for: .milliseconds(100))
        }
        NSApp.activate(ignoringOtherApps: true)
    }

    private func hide(closeApp: Bool) {
        Task {
            if await SharedPreferences.menuBarExtraInBackground.get() {
                hide0(closeApp: closeApp)
            } else {
                if closeApp {
                    NSApp.terminate(nil)
                } else {
                    NSApp.keyWindow?.close()
                }
            }
        }
    }

    private func hide0(closeApp: Bool) {
        if closeApp || NSApp.keyWindow?.identifier?.rawValue == "main" {
            let transformState = ProcessApplicationTransformState(kProcessTransformToUIElementApplication)
            var psn = ProcessSerialNumber(highLongOfPSN: 0, lowLongOfPSN: UInt32(kCurrentProcess))
            TransformProcessType(&psn, transformState)
            NSApp.setActivationPolicy(.accessory)
        }
        NSApp.keyWindow?.close()
    }
}
