import Library
import NetworkExtension
import Perception
import SwiftUI

@MainActor
public struct ToolsView: View {
    @EnvironmentModel private var environments: ExtensionEnvironments
    @EnvironmentModel private var peerStore: TailscaleSSHPeerStore
    @EnvironmentModel private var tailscaleViewModel: TailscaleStatusViewModel
    @StateModel private var viewModel = SettingViewModel()
    @StateModel private var usbipViewModel = USBIPStatusViewModel()
    @StateModel private var vpnViewModel = VPNStatusViewModel()
    #if os(macOS)
        @StateModel private var usbipProviderViewModel = USBIPProviderViewModel()
    #endif
    #if os(iOS)
        @State private var showCrashReportList = false
        @State private var showOOMReportList = false
        @State private var showPowerReportList = false
        @State private var remoteServers: [RemoteServer] = []
        @Environment(\.remoteControlInToolbar) private var remoteControlInToolbar
    #endif
    #if !os(tvOS)
        @EnvironmentModel private var sendManager: TaildropSendManager
        @State private var sshPromptPeer: TailscalePeerData?
        @State private var sshPromptEndpointTag: String = ""
        @State private var sshPresentedSession: TailscaleSSHPresentedSession?
        @State private var pendingSSHSession: TailscaleSSHPresentedSession?
        @State private var taildropEndpointTag: String?
    #endif

    public init() {}

    public var body: some View {
        WithPerceptionTracking {
            @Bindable var tailscaleViewModel = tailscaleViewModel
            @Bindable var vpnViewModel = vpnViewModel
            FormView {
                if !tailscaleViewModel.endpoints.isEmpty || !vpnViewModel.endpoints.isEmpty {
                    Section("Endpoints") {
                        ForEach(tailscaleViewModel.endpoints) { endpoint in
                            WithPerceptionTracking {
                                FormNavigationLink {
                                    TailscaleEndpointView(viewModel: tailscaleViewModel, endpointTag: endpoint.endpointTag)
                                } label: {
                                    HStack {
                                        Group {
                                            if tailscaleViewModel.endpoints.count == 1 {
                                                Label("Tailscale", systemImage: "point.3.filled.connected.trianglepath.dotted")
                                            } else {
                                                Label("Tailscale: \(endpoint.endpointTag)", systemImage: "point.3.filled.connected.trianglepath.dotted")
                                            }
                                        }
                                        if endpoint.backendState == "Stopped" {
                                            Spacer()
                                            Text(endpoint.stateText)
                                                .foregroundStyle(.secondary)
                                        }
                                        #if !os(tvOS)
                                            if endpoint.isRunning, sendManager.hasFailedSessions(endpointTag: endpoint.endpointTag) {
                                                Spacer()
                                                Image(systemName: "exclamationmark.circle.fill")
                                                    .foregroundStyle(.red)
                                            }
                                        #endif
                                    }
                                    #if !os(tvOS)
                                    .badge(sendManager.hasFailedSessions(endpointTag: endpoint.endpointTag) ? 0 : Int(endpoint.unreadFileCount))
                                    #endif
                                }
                                #if !os(tvOS)
                                .contextMenu {
                                    let sshPeers = endpoint.userGroups.flatMap(\.peers).filter(endpoint.canSSH)
                                    if sshPeers.count == 1 {
                                        Button {
                                            handleSSH(sshPeers[0], endpointTag: endpoint.endpointTag)
                                        } label: {
                                            Label("Connect via SSH", systemImage: "terminal")
                                        }
                                    } else if sshPeers.count > 1 {
                                        Section("Connect via SSH") {
                                            ForEach(sshPeers) { peer in
                                                Button(peer.displayName) {
                                                    handleSSH(peer, endpointTag: endpoint.endpointTag)
                                                }
                                            }
                                        }
                                    }
                                }
                                #endif
                            }
                        }
                        ForEach(vpnViewModel.endpoints.filter { $0.endpointType == "netbird" }, id: \.endpointTag) { endpoint in
                            WithPerceptionTracking {
                                FormNavigationLink {
                                    NetBirdEndpointView(vpnViewModel: vpnViewModel, endpointTag: endpoint.endpointTag)
                                } label: {
                                    HStack {
                                        Label(vpnViewModel.title(for: endpoint), systemImage: "point.3.filled.connected.trianglepath.dotted")
                                        if endpoint.state == "suspended" {
                                            Spacer()
                                            Text(endpoint.stateText)
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                }
                            }
                        }
                        ForEach(vpnViewModel.endpoints.filter { $0.endpointType != "netbird" }, id: \.endpointTag) { endpoint in
                            WithPerceptionTracking {
                                FormNavigationLink {
                                    VPNEndpointView(viewModel: vpnViewModel, endpointTag: endpoint.endpointTag)
                                } label: {
                                    Label(vpnViewModel.title(for: endpoint), systemImage: "network.badge.shield.half.filled")
                                }
                            }
                        }
                    }
                }

                if !usbipViewModel.servers.isEmpty {
                    Section("Services") {
                        ForEach(usbipViewModel.servers) { server in
                            WithPerceptionTracking {
                                FormNavigationLink {
                                    #if os(macOS)
                                        USBIPServerView(viewModel: usbipViewModel, serverTag: server.serverTag)
                                            .environmentModel(usbipProviderViewModel)
                                    #else
                                        USBIPServerView(viewModel: usbipViewModel, serverTag: server.serverTag)
                                    #endif
                                } label: {
                                    if usbipViewModel.servers.count == 1 {
                                        Label("USB/IP", systemImage: "externaldrive.connected.to.line.below")
                                    } else {
                                        Label("USB/IP: \(server.serverTag)", systemImage: "externaldrive.connected.to.line.below")
                                    }
                                }
                            }
                        }
                    }
                }

                Section("Network") {
                    FormNavigationLink {
                        NetworkQualityView()
                    } label: {
                        Label("Network Quality", systemImage: "network")
                    }
                    FormNavigationLink {
                        STUNTestView()
                    } label: {
                        Label("STUN Test", systemImage: "arrow.triangle.swap")
                    }
                }

                // Crash/OOM reports and device checks read the local device, which the
                // remote control API does not reach.
                if environments.remoteServer == nil {
                    Section("Debug") {
                        #if os(iOS)
                            NavigationLink(isActive: $showCrashReportList) {
                                CrashReportListView()
                            } label: {
                                Label("Crash Report", systemImage: "ladybug.fill")
                                    .badge(environments.crashReportManager.unreadCount)
                            }
                            .onReceive(NotificationCenter.default.publisher(for: .reportReceived)) { notification in
                                Task {
                                    try? await Task.sleep(nanoseconds: NSEC_PER_MSEC * 300)
                                    if let reportType = notification.object as? ReportType {
                                        switch reportType {
                                        case .crash:
                                            showCrashReportList = true
                                        case .oom:
                                            showOOMReportList = true
                                        case .power:
                                            showPowerReportList = true
                                        }
                                    }
                                }
                            }
                            NavigationLink(isActive: $showOOMReportList) {
                                OOMReportListView()
                            } label: {
                                Label("OOM Report", systemImage: "memorychip")
                                    .badge(environments.oomReportManager.unreadCount)
                            }
                            NavigationLink(isActive: $showPowerReportList) {
                                PowerReportListView()
                            } label: {
                                Label("Power Report", systemImage: "battery.50percent")
                                    .badge(environments.powerReportManager.unreadCount)
                            }
                        #else
                            FormNavigationLink {
                                CrashReportListView()
                            } label: {
                                #if os(tvOS)
                                    HStack {
                                        Label("Crash Report", systemImage: "ladybug.fill")
                                        Spacer()
                                        if environments.crashReportManager.unreadCount > 0 {
                                            Text(verbatim: "\(environments.crashReportManager.unreadCount)")
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                #else
                                    Label("Crash Report", systemImage: "ladybug.fill")
                                        .badge(environments.crashReportManager.unreadCount)
                                #endif
                            }
                        #endif
                        #if !os(iOS)
                            FormNavigationLink {
                                OOMReportListView()
                            } label: {
                                #if os(tvOS)
                                    HStack {
                                        Label("OOM Report", systemImage: "memorychip")
                                        Spacer()
                                        if environments.oomReportManager.unreadCount > 0 {
                                            Text(verbatim: "\(environments.oomReportManager.unreadCount)")
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                #else
                                    Label("OOM Report", systemImage: "memorychip")
                                        .badge(environments.oomReportManager.unreadCount)
                                #endif
                            }
                            FormNavigationLink {
                                PowerReportListView()
                            } label: {
                                #if os(tvOS)
                                    HStack {
                                        Label("Power Report", systemImage: "battery.50percent")
                                        Spacer()
                                        if environments.powerReportManager.unreadCount > 0 {
                                            Text(verbatim: "\(environments.powerReportManager.unreadCount)")
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                #else
                                    Label("Power Report", systemImage: "battery.50percent")
                                        .badge(environments.powerReportManager.unreadCount)
                                #endif
                            }
                        #endif
                        FormTextItem("Taiwan Flag Available", "touchid") {
                            if viewModel.isLoading {
                                Text("Loading...")
                                    .onAppear {
                                        Task.detached {
                                            await viewModel.checkTaiwanFlagAvailability()
                                        }
                                    }
                            } else {
                                Text(viewModel.taiwanFlagAvailable.toString())
                            }
                        }
                    }
                }
            }
            .modifier(ConnectionLifecycleObserver(profile: environments.extensionProfile, remoteServerID: environments.remoteServer?.id, onActive: { usbipViewModel.subscribe() }, onInactive: { usbipViewModel.cancel() }))
            .modifier(ConnectionLifecycleObserver(profile: environments.extensionProfile, remoteServerID: environments.remoteServer?.id, onActive: { vpnViewModel.subscribe() }, onInactive: { vpnViewModel.cancel() }))
            #if os(macOS)
                .modifier(ConnectionLifecycleObserver(profile: environments.extensionProfile, remoteServerID: environments.remoteServer?.id, onActive: { usbipProviderViewModel.start() }, onInactive: { usbipProviderViewModel.cancel() }))
            #endif
                .alert($tailscaleViewModel.alert)
                .alert($vpnViewModel.alert)
            #if os(iOS)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        if !remoteServers.isEmpty, !remoteControlInToolbar {
                            othersMenu
                        }
                    }
                }
                .onAppear {
                    Task { await reloadRemoteServers() }
                }
                .onReceive(NotificationCenter.default.publisher(for: .remoteServersUpdated)) { _ in
                    Task { await reloadRemoteServers() }
                }
            #endif
            #if !os(tvOS)
            .background {
                NavigationDestinationCompat(isPresented: Binding(
                    get: { taildropEndpointTag != nil },
                    set: { newValue in
                        if !newValue {
                            taildropEndpointTag = nil
                        }
                    }
                )) {
                    if let taildropEndpointTag {
                        TaildropView(endpointTag: taildropEndpointTag)
                    }
                }
            }
            .onAppear {
                resolveTaildropNavigation()
            }
            .onChangeCompat(of: environments.pendingTaildropEndpointTag) { _ in
                resolveTaildropNavigation()
            }
            .onChangeCompat(of: tailscaleViewModel.endpoints.map(\.endpointTag)) { _ in
                resolveTaildropNavigation()
            }
            .onChangeCompat(of: tailscaleViewModel.endpoint(tag: sshPromptEndpointTag)?.backendState) { state in
                if state == "Stopped" {
                    pendingSSHSession = nil
                    sshPromptPeer = nil
                }
            }
            .platformSheet(item: $sshPromptPeer, size: PlatformSheetSize(minWidth: 360, minHeight: 220), onDismiss: {
                if let session = pendingSSHSession {
                    pendingSSHSession = nil
                    sshPresentedSession = session
                }
            }) { peer in
                TailscaleSSHPromptView(peer: peer, endpointTag: sshPromptEndpointTag, onConnect: { session in pendingSSHSession = session })
            }
            .terminalPresentation(item: $sshPresentedSession)
            #endif
        }
    }

    #if os(iOS)
        private var othersMenu: some View {
            Menu {
                RemoteControlMenuItems(servers: remoteServers)
            } label: {
                Label("Others", systemImage: "line.3.horizontal.circle")
            }
        }

        private func reloadRemoteServers() async {
            remoteServers = await (try? RemoteServerManager.list()) ?? []
        }
    #endif

    #if !os(tvOS)
        private func resolveTaildropNavigation() {
            guard let requested = environments.pendingTaildropEndpointTag, let endpoint = tailscaleViewModel.endpoint(tag: requested) ?? tailscaleViewModel.endpoints.first else { return }
            environments.pendingTaildropEndpointTag = nil
            if endpoint.isRunning {
                taildropEndpointTag = endpoint.endpointTag
            }
        }

        private func handleSSH(_ peer: TailscalePeerData, endpointTag: String) {
            Task {
                let quickPeers = await SharedPreferences.tailscaleSSHQuickConnectPeers.get()
                if quickPeers.contains(peer.stableID) {
                    let usernames = await SharedPreferences.tailscaleSSHRememberedUsernames.get()
                    let termTypes = await SharedPreferences.tailscaleSSHRememberedTerminalTypes.get()
                    #if os(macOS)
                        let forwardAgent = await SharedPreferences.tailscaleSSHForwardAgent.get()
                    #else
                        let forwardAgent = false
                    #endif
                    guard tailscaleViewModel.endpoint(tag: endpointTag)?.isRunning == true else { return }
                    sshPresentedSession = TailscaleSSHPresentedSession(
                        endpointTag: endpointTag,
                        peerDisplayName: peer.displayName,
                        peerAddress: peer.tailscaleIPs.first!,
                        username: usernames[peer.stableID] ?? "root",
                        terminalType: termTypes[peer.stableID] ?? "xterm-256color",
                        hostKeys: peer.sshHostKeys,
                        forwardAgent: forwardAgent
                    )
                } else {
                    guard tailscaleViewModel.endpoint(tag: endpointTag)?.isRunning == true else { return }
                    sshPromptEndpointTag = endpointTag
                    sshPromptPeer = peer
                }
            }
        }
    #endif
}
