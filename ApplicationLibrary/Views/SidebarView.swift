import Library
import Perception
import SwiftUI

#if !os(tvOS)
    private extension Binding where Value == NavigationPage {
        var optionalSelection: Binding<NavigationPage?> {
            Binding<NavigationPage?>(
                get: { wrappedValue },
                set: { newValue in
                    if let newValue {
                        wrappedValue = newValue
                    }
                }
            )
        }
    }

    @available(iOS 16.0, macOS 13.0, *)
    private struct SidebarContentView: View {
        @Binding var selection: NavigationPage
        @Binding var localSelection: NavigationPage
        let profile: ExtensionProfile
        @EnvironmentModel private var tailscaleViewModel: TailscaleStatusViewModel
        @EnvironmentModel private var sendManager: TaildropSendManager
        var environments: ExtensionEnvironments
        @State private var hasGroups = false

        var body: some View {
            WithPerceptionTracking {
                let toolsBadgeCount = environments.toolsBadgeCount + sendManager.failedSessionCount(in: tailscaleViewModel)
                List(selection: $localSelection.optionalSelection) {
                    if profile.status.isConnectedStrict {
                        NavigationPage.dashboard.label.tag(NavigationPage.dashboard)
                        if hasGroups {
                            NavigationPage.groups.label.tag(NavigationPage.groups)
                        }
                        NavigationPage.connections.label.tag(NavigationPage.connections)
                        ForEach(NavigationPage.sidebarDefaultPages, id: \.self) { it in
                            it.label
                                .badge(it == .tools ? toolsBadgeCount : 0)
                        }
                    } else {
                        ForEach(NavigationPage.allCases.filter { $0.visible(profile) }, id: \.self) { it in
                            it.label
                                .badge(it == .tools ? toolsBadgeCount : 0)
                        }
                    }
                }
                .listStyle(.sidebar)
                .scrollDisabled(true)
                .onAppear {
                    localSelection = selection
                }
                .onChangeCompat(of: selection) { newValue in
                    if localSelection != newValue {
                        localSelection = newValue
                    }
                }
                .onChangeCompat(of: localSelection) { newValue in
                    if selection != newValue {
                        Task { @MainActor in
                            selection = newValue
                        }
                    }
                }
                .onChangeCompat(of: profile.status) {
                    if !localSelection.visible(profile) {
                        Task { @MainActor in
                            localSelection = .dashboard
                        }
                    }
                }
                .task { [commandClient = environments.commandClient] in
                    for await newValue in Perceptions({ Variant.screenshotMode || commandClient.groups?.isEmpty == false }) {
                        hasGroups = newValue
                        if !newValue, localSelection == .groups {
                            localSelection = .dashboard
                        }
                    }
                }
            }
        }
    }

    @available(iOS 16.0, macOS 13.0, *)
    private struct RemoteSidebarContentView: View {
        @Binding var selection: NavigationPage
        @Binding var localSelection: NavigationPage
        let environments: ExtensionEnvironments
        @EnvironmentModel private var tailscaleViewModel: TailscaleStatusViewModel
        @EnvironmentModel private var sendManager: TaildropSendManager
        @State private var hasGroups = false

        var body: some View {
            WithPerceptionTracking {
                let toolsBadgeCount = environments.toolsBadgeCount + sendManager.failedSessionCount(in: tailscaleViewModel)
                List(selection: $localSelection.optionalSelection) {
                    NavigationPage.dashboard.label.tag(NavigationPage.dashboard)
                    if hasGroups {
                        NavigationPage.groups.label.tag(NavigationPage.groups)
                    }
                    if environments.commandClient.isConnected {
                        NavigationPage.connections.label.tag(NavigationPage.connections)
                    }
                    ForEach(NavigationPage.sidebarDefaultPages, id: \.self) { it in
                        it.label
                            .badge(it == .tools ? toolsBadgeCount : 0)
                    }
                }
                .listStyle(.sidebar)
                .scrollDisabled(true)
                .onAppear {
                    localSelection = selection
                }
                .onChangeCompat(of: selection) { newValue in
                    if localSelection != newValue {
                        localSelection = newValue
                    }
                }
                .onChangeCompat(of: localSelection) { newValue in
                    if selection != newValue {
                        Task { @MainActor in
                            selection = newValue
                        }
                    }
                }
                .task { [commandClient = environments.commandClient] in
                    for await newValue in Perceptions({ commandClient.groups?.isEmpty == false }) {
                        hasGroups = newValue
                        if !newValue, localSelection == .groups {
                            localSelection = .dashboard
                        }
                    }
                }
                .task { [commandClient = environments.commandClient] in
                    for await isConnected in Perceptions({ commandClient.isConnected }) where !isConnected {
                        if localSelection == .connections {
                            localSelection = .dashboard
                        }
                    }
                }
                .onDisappear {
                    if localSelection == .groups || localSelection == .connections {
                        Task { @MainActor in
                            localSelection = .dashboard
                        }
                    }
                }
            }
        }
    }

    @available(iOS 16.0, macOS 13.0, *)
    public struct SidebarView: View {
        @Binding var selection: NavigationPage
        @EnvironmentModel private var environments: ExtensionEnvironments
        @EnvironmentModel private var tailscaleViewModel: TailscaleStatusViewModel
        @EnvironmentModel private var sendManager: TaildropSendManager
        @State private var localSelection: NavigationPage = .dashboard

        public init(selection: Binding<NavigationPage>) {
            _selection = selection
        }

        public var body: some View {
            WithPerceptionTracking {
                if environments.remoteServer != nil {
                    remoteContent
                } else if environments.extensionProfileLoading {
                    ProgressView()
                } else if let profile = environments.extensionProfile {
                    SidebarContentView(
                        selection: $selection,
                        localSelection: $localSelection,
                        profile: profile,
                        environments: environments
                    )
                } else {
                    disconnectedContent
                }
            }
        }

        private var remoteContent: some View {
            RemoteSidebarContentView(
                selection: $selection,
                localSelection: $localSelection,
                environments: environments
            )
        }

        private var disconnectedContent: some View {
            let toolsBadgeCount = environments.toolsBadgeCount + sendManager.failedSessionCount(in: tailscaleViewModel)
            return List(selection: $localSelection.optionalSelection) {
                ForEach(NavigationPage.allCases.filter { $0.visible(nil) }, id: \.self) { it in
                    it.label
                        .badge(it == .tools ? toolsBadgeCount : 0)
                }
            }
            .listStyle(.sidebar)
            .scrollDisabled(true)
            .onAppear {
                localSelection = selection
            }
            .onChangeCompat(of: selection) { newValue in
                if localSelection != newValue {
                    localSelection = newValue
                }
            }
            .onChangeCompat(of: localSelection) { newValue in
                if selection != newValue {
                    Task { @MainActor in
                        selection = newValue
                    }
                }
            }
        }
    }
#endif
