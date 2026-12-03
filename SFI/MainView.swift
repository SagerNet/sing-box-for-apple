import ApplicationLibrary
import Libbox
import Library
import NetworkExtension
import SwiftUI

struct MainView: View {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @EnvironmentObject private var environments: ExtensionEnvironments
    @EnvironmentObject private var sendManager: TaildropSendManager

    @State private var selection: NavigationPage = {
        if Variant.screenshotMode,
           let pageValue = ProcessInfo.processInfo.environment["SCREENSHOT_PAGE"],
           let page = NavigationPage(snapshotValue: pageValue)
        {
            return page
        }
        return .dashboard
    }()

    @State private var importProfile: LibboxProfileContent?
    @State private var importRemoteProfile: LibboxImportRemoteProfile?
    @State private var alert: AlertState?
    @State private var showGroups = false
    @State private var showConnections = false
    @State private var buttonState = ButtonVisibilityState()
    @State private var initializedTabs: Set<NavigationPage> = []
    @State private var remoteServers: [RemoteServer] = []

    private let profileEditor: (Binding<String>, Bool) -> AnyView = { text, isEditable in
        AnyView(ProfileEditorWrapperView(text: text, isEditable: isEditable))
    }

    private let ghosttyConfigEditor: (Binding<String>) -> AnyView = { text in
        AnyView(GhosttyConfigEditorWrapperView(text: text))
    }

    private var tabViewContent: some View {
        TabView(selection: $selection) {
            ForEach(NavigationPage.tabPages, id: \.self) { page in
                NavigationStackCompat {
                    tabContent(for: page)
                }
                .tag(page)
                .tabItem { page.label }
                .badge(page == .tools ? environments.toolsBadgeCount + sendManager.failedSessionCount : 0)
            }
        }
    }

    private var sidebarPages: [NavigationPage] {
        var pages: [NavigationPage] = [.dashboard]
        if buttonState.showGroupsButton {
            pages.append(.groups)
        }
        if buttonState.showConnectionsButton {
            pages.append(.connections)
        }
        pages.append(contentsOf: NavigationPage.sidebarDefaultPages)
        return pages
    }

    @available(iOS 18.0, *)
    private var adaptiveTabViewContent: some View {
        TabView(selection: $selection) {
            ForEach(sidebarPages) { page in
                Tab(value: page) {
                    TabBarPlacementReader { tabBarPlacement in
                        sidebarPageContent(for: page, remoteControlInToolbar: tabBarPlacement == .sidebar)
                    }
                } label: {
                    page.label
                }
                .badge(page == .tools ? environments.toolsBadgeCount + sendManager.failedSessionCount : 0)
            }
        }
        .tabViewStyle(.sidebarAdaptable)
        .onChangeCompat(of: sidebarPages) { pages in
            if !pages.contains(selection) {
                selection = .dashboard
            }
        }
    }

    @available(iOS 16.0, *)
    private var splitViewContent: some View {
        NavigationSplitView {
            SidebarView(selection: $selection)
        } detail: {
            sidebarPageContent(for: selection, remoteControlInToolbar: true)
                .id(selection)
        }
    }

    @available(iOS 18.0, *)
    private struct TabBarPlacementReader<Content: View>: View {
        @Environment(\.tabBarPlacement) private var tabBarPlacement
        @ViewBuilder let content: (TabBarPlacement?) -> Content

        var body: some View {
            content(tabBarPlacement)
        }
    }

    private func sidebarPageContent(for page: NavigationPage, remoteControlInToolbar: Bool) -> some View {
        NavigationStackCompat {
            page.contentView
                .navigationTitle(page.title)
                .toolbar {
                    if remoteControlInToolbar, environments.remoteServer != nil || !remoteServers.isEmpty {
                        ToolbarItem(placement: .topBarLeading) {
                            remoteControlPicker
                        }
                        if #available(iOS 26.0, *) {
                            ToolbarSpacer(.fixed, placement: .topBarLeading)
                        }
                    }
                    ToolbarItem(placement: .topBarLeading) {
                        serviceToolbarItem
                    }
                }
        }
        .environment(\.remoteControlInToolbar, remoteControlInToolbar)
    }

    private var remoteControlPicker: some View {
        Menu {
            RemoteControlMenuItems(servers: remoteServers)
        } label: {
            Text(environments.remoteServer?.displayName ?? String(localized: "Local Device"))
        }
    }

    @ViewBuilder
    private var serviceToolbarItem: some View {
        if environments.remoteServer != nil {
            Button {
                environments.exitRemoteControl()
            } label: {
                HStack(spacing: 8) {
                    RemoteUptimeText(commandClient: environments.commandClient)
                    Image(systemName: "antenna.radiowaves.left.and.right.slash")
                }
            }
            .accessibilityLabel("Disconnect")
        } else {
            StartStopButton(showsRuntimeDuration: true)
        }
    }

    private func reloadRemoteServers() async {
        remoteServers = await (try? RemoteServerManager.list()) ?? []
    }

    @ViewBuilder
    private var rootContent: some View {
        if #available(iOS 18.0, *), SidebarLayout.isEnabled(horizontalSizeClass) {
            adaptiveTabViewContent
        } else if #available(iOS 16.0, *), SidebarLayout.isEnabled(horizontalSizeClass) {
            splitViewContent
        } else {
            tabViewContent
                .onAppear {
                    if !NavigationPage.tabPages.contains(selection) {
                        selection = .dashboard
                    }
                }
        }
    }

    var body: some View {
        if Variant.screenshotMode {
            mainBody.preferredColorScheme(.dark)
        } else {
            mainBody
        }
    }

    @ViewBuilder
    private func tabContent(for page: NavigationPage) -> some View {
        let accessory = accessoryInset
            .transaction { transaction in
                if !initializedTabs.contains(page) {
                    transaction.disablesAnimations = true
                }
            }
        let content = page.contentView
            .navigationTitle(page.title)
            .onAppear {
                if !initializedTabs.contains(page) {
                    DispatchQueue.main.async {
                        initializedTabs.insert(page)
                    }
                }
            }
        if page == .logs {
            TabAccessoryContainer(
                content: content.navigationBarTitleDisplayMode(.inline),
                accessory: accessory
            )
        } else {
            TabAccessoryContainer(
                content: content,
                accessory: accessory
            )
        }
    }

    private struct TabAccessoryContainer<Content: View, Accessory: View>: View {
        @State private var accessoryHeight: CGFloat = 0
        let content: Content
        let accessory: Accessory

        var body: some View {
            content
                .environment(\.tabBottomInset, accessoryHeight)
                .overlay(alignment: .bottom) {
                    accessory.background(
                        GeometryReader { proxy in
                            Color.clear.preference(key: AccessoryHeightKey.self, value: proxy.size.height)
                        }
                    )
                }
                .onPreferenceChange(AccessoryHeightKey.self) { newValue in
                    accessoryHeight = newValue
                }
        }
    }

    @ViewBuilder
    private var accessoryInset: some View {
        if environments.remoteServer != nil {
            remoteStatusBarPill
        } else if let profile = environments.extensionProfile, !environments.extensionProfileLoading, !environments.emptyProfiles {
            AccessoryInset(profile: profile) {
                statusBarPill
            } fab: {
                fabInset
            }
        }
    }

    private var fabInset: some View {
        HStack {
            Spacer()
            FABStartButton()
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .padding(.bottom, 12)
    }

    private var statusBarPill: some View {
        bottomAccessoryContent
            .frame(maxWidth: .infinity)
            .frame(height: 44)
            .modifier(AccessoryPillBackgroundModifier(cornerRadius: 22))
            .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 12)
    }

    private var remoteStatusBarPill: some View {
        remoteAccessoryContent
            .frame(maxWidth: .infinity)
            .frame(height: 44)
            .modifier(AccessoryPillBackgroundModifier(cornerRadius: 22))
            .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 12)
    }

    private var remoteAccessoryContent: some View {
        HStack(spacing: 12) {
            RemoteStatusText(
                commandClient: environments.commandClient,
                serverName: environments.remoteServer?.displayName ?? ""
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            NavigationButtonsView(
                showGroupsButton: buttonState.showGroupsButton,
                showConnectionsButton: buttonState.showConnectionsButton,
                groupsCount: buttonState.groupsCount,
                connectionsCount: buttonState.connectionsCount,
                onGroupsTap: { showGroups = true },
                onConnectionsTap: { showConnections = true }
            )
            Divider()
            RemoteUptimeText(commandClient: environments.commandClient)
            Button {
                environments.exitRemoteControl()
            } label: {
                Label("Disconnect", systemImage: "antenna.radiowaves.left.and.right.slash")
                    .labelStyle(.iconOnly)
            }
        }
        .padding(.horizontal)
        .tint(.primary)
        .buttonStyle(BarItemButtonStyle())
    }

    private struct RemoteStatusText: View {
        @ObservedObject var commandClient: CommandClient
        let serverName: String

        var body: some View {
            statusText
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }

        private var statusText: Text {
            if commandClient.isConnected {
                return Text(serverName)
            } else {
                return Text("Connecting...")
            }
        }
    }

    private struct AccessoryPillBackgroundModifier: ViewModifier {
        let cornerRadius: CGFloat
        func body(content: Content) -> some View {
            if #available(iOS 26.0, *), !Variant.debugNoIOS26 {
                content.glassEffect(.regular.interactive(), in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            } else {
                content.background(.bar, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            }
        }
    }

    private var bottomAccessoryContent: some View {
        HStack(spacing: 12) {
            if let profile = environments.extensionProfile {
                StatusText(profile: profile)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            }
            NavigationButtonsView(
                showGroupsButton: buttonState.showGroupsButton,
                showConnectionsButton: buttonState.showConnectionsButton,
                groupsCount: buttonState.groupsCount,
                connectionsCount: buttonState.connectionsCount,
                onGroupsTap: { showGroups = true },
                onConnectionsTap: { showConnections = true }
            )
            Divider()
            StartStopButton(showsRuntimeDuration: true)
        }
        .padding(.horizontal)
        .tint(.primary)
        .buttonStyle(BarItemButtonStyle())
    }

    private struct BarItemButtonStyle: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .opacity(configuration.isPressed ? 0.5 : 1)
                .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
        }
    }

    private var mainBody: some View {
        rootContent
            .onAppear {
                updateButtonVisibility()
                Task { await reloadRemoteServers() }
            }
            .onReceive(NotificationCenter.default.publisher(for: .remoteServersUpdated)) { _ in
                Task { await reloadRemoteServers() }
            }
            .onReceive(environments.commandClient.$groups) { _ in
                Task { @MainActor in updateButtonVisibility() }
            }
            .onReceive(environments.commandClient.$connections) { _ in
                Task { @MainActor in updateButtonVisibility() }
            }
            .onReceive(environments.commandClient.$hasAnyConnection) { _ in
                Task { @MainActor in updateButtonVisibility() }
            }
            .onReceive(environments.commandClient.$isConnected) { _ in
                Task { @MainActor in updateButtonVisibility() }
            }
            .onReceive(environments.commandClient.statusPublisher) { _ in
                Task { @MainActor in updateButtonVisibility() }
            }
            .onReceive(environments.$remoteServer) { _ in
                Task { @MainActor in updateButtonVisibility() }
            }
            .onReceive(NotificationCenter.default.publisher(for: .NEVPNStatusDidChange)) { _ in
                Task { @MainActor in updateButtonVisibility() }
            }
            .onReceive(environments.$extensionProfile) { _ in
                Task { @MainActor in updateButtonVisibility() }
            }
            .onReceive(environments.$emptyProfiles) { _ in
                Task { @MainActor in updateButtonVisibility() }
            }
            .sheet(isPresented: $showGroups) {
                GroupsSheetContent()
            }
            .sheet(isPresented: $showConnections) {
                ConnectionsSheetContent()
            }
            .onChangeCompat(of: buttonState.showGroupsButton) { newValue in
                if !newValue {
                    showGroups = false
                }
            }
            .onChangeCompat(of: buttonState.showConnectionsButton) { newValue in
                if !newValue {
                    showConnections = false
                }
            }
            .onAppear {
                environments.postReload()
            }
            .alert($alert)
            .globalChecks()
            .onChangeCompat(of: scenePhase) { newValue in
                if newValue == .active {
                    environments.postReload()
                }
            }
            .onChangeCompat(of: selection) { newValue in
                if newValue == .logs {
                    environments.connect()
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .reportReceived)) { _ in
                Task {
                    await environments.crashReportManager.refresh()
                    await environments.oomReportManager.refresh()
                    selection = .tools
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .navigateToSettingsPage)) { notification in
                guard notification.object is SettingsPage else { return }
                selection = .settings
            }
            .environment(\.selection, $selection)
            .environment(\.importProfile, $importProfile)
            .environment(\.importRemoteProfile, $importRemoteProfile)
            .environment(\.profileEditor, profileEditor)
            .environment(\.ghosttyConfigEditor, ghosttyConfigEditor)
            .handlesExternalEvents(preferring: [], allowing: ["*"])
            .onOpenURL(perform: openURL)
    }

    private func updateButtonVisibility() {
        var newState = buttonState
        if environments.remoteServer != nil {
            newState.update(remoteClient: environments.commandClient)
        } else {
            newState.update(
                profile: environments.extensionProfile,
                commandClient: environments.commandClient
            )
        }
        if newState != buttonState {
            buttonState = newState
        }
    }

    private struct AccessoryHeightKey: PreferenceKey {
        static var defaultValue: CGFloat = 0
        static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
            value = max(value, nextValue())
        }
    }

    private struct AccessoryInset<StatusBar: View, FAB: View>: View {
        @ObservedObject var profile: ExtensionProfile
        @ViewBuilder let statusBar: () -> StatusBar
        @ViewBuilder let fab: () -> FAB

        var body: some View {
            ZStack(alignment: .bottomTrailing) {
                if profile.status == .disconnected {
                    fab()
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                } else {
                    statusBar()
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(.spring(response: 0.35, dampingFraction: 0.8), value: profile.status)
        }
    }

    private struct FABStartButton: View {
        @EnvironmentObject private var environments: ExtensionEnvironments
        @State private var alert: AlertState?

        var body: some View {
            Button {
                guard let profile = environments.extensionProfile else { return }
                Task {
                    do {
                        try await profile.start()
                    } catch {
                        alert = AlertState(action: "start service", error: error)
                    }
                }
            } label: {
                Label("Start", systemImage: "play.fill")
                    .labelStyle(.iconOnly)
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(.primary)
                    .frame(width: 56, height: 56)
                    .modifier(FABBackgroundModifier())
                    .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(environments.extensionProfile == nil || environments.emptyProfiles)
            .alert($alert)
        }

        private struct FABBackgroundModifier: ViewModifier {
            func body(content: Content) -> some View {
                if #available(iOS 26.0, *), !Variant.debugNoIOS26 {
                    content.glassEffect(.regular, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                } else {
                    content.background(.bar, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
            }
        }
    }

    private struct StatusText: View {
        @ObservedObject var profile: ExtensionProfile

        var body: some View {
            statusText
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .fixedSize()
        }

        private var statusText: Text {
            switch profile.status {
            case .disconnected:
                return Text("Stopped")
            case .connecting:
                return Text("Starting")
            case .connected:
                return Text("Started")
            case .reasserting:
                return Text("Reasserting")
            case .disconnecting:
                return Text("Stopping")
            default:
                return Text("Unknown")
                    .foregroundColor(.red)
            }
        }
    }

    private func openURL(url: URL) {
        if url.schemeAction == "taildrop" {
            environments.pendingTaildropEndpointTag = url.schemeQueryValue("endpoint") ?? ""
            selection = .tools
        } else if url.host == "import-remote-profile" {
            var error: NSError?
            importRemoteProfile = LibboxParseRemoteProfileImportLink(url.absoluteString, &error)
            if let error {
                alert = AlertState(action: "parse remote profile import link", error: error)
            }
        } else if url.pathExtension == "bpf" {
            do {
                importProfile = try url.withSecurityScopedAccess {
                    try .from(Data(contentsOf: url))
                }
            } catch {
                alert = AlertState(action: "import profile from URL", error: error)
            }
        } else {
            alert = AlertState(errorMessage: String(localized: "Handled unknown URL \(url.absoluteString)"))
        }
    }
}
