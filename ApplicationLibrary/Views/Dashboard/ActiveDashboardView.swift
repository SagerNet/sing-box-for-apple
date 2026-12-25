import Foundation
import Libbox
import Library
import Perception
import SwiftUI

@MainActor public struct ActiveDashboardView: View {
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentModel private var environments: ExtensionEnvironments
    @EnvironmentModel private var profile: ExtensionProfile
    @Bindable private var coordinator: DashboardViewModel
    private let cardConfiguration: DashboardCardConfiguration
    #if os(tvOS)
        @State private var showCardManagement = false
        @State private var showGroups = false
        @State private var showConnections = false
        @State private var buttonState = ButtonVisibilityState()
    #endif

    public init(coordinator: DashboardViewModel, cardConfiguration: DashboardCardConfiguration) {
        _coordinator = Bindable(coordinator)
        self.cardConfiguration = cardConfiguration
    }

    public var body: some View {
        WithPerceptionTracking {
            viewContent
        }
    }

    @ViewBuilder private var viewContent: some View {
        if coordinator.isLoading {
            ProgressView()
            #if os(iOS) || os(tvOS)
                .onAppear {
                    Task {
                        await coordinator.reload()
                    }
                }
            #endif
        } else {
            content.onAppear {
                guard !Variant.screenshotMode, profile.status.isConnected else {
                    return
                }
                Task {
                    await coordinator.reloadSystemProxy()
                }
            }.onChangeCompat(of: profile.status) { status in
                guard !Variant.screenshotMode, status == .connected else {
                    return
                }
                Task {
                    await coordinator.reloadSystemProxy()
                }
            }
        }
    }

    private var content: some View {
        overviewPage
        #if os(tvOS)
            .safeAreaInset(edge: .top, spacing: 16) {
                HStack(spacing: 16) {
                    navigationButtons
                    Spacer()
                    Button {
                        showCardManagement = true
                    } label: {
                        Image(systemName: "square.grid.2x2")
                    }
                    StartStopButton()
                }
                .actionButtonStyle()
                .focusSection()
            }
            .navigationDestination(isPresented: $showGroups) {
                GroupListView()
                    .navigationTitle("Groups")
                    .toolbar {
                        ToolbarItemGroup(placement: .topBarLeading) {
                            BackButton()
                        }
                    }
            }
            .navigationDestination(isPresented: $showConnections) {
                ConnectionListView()
                    .navigationTitle("Connections")
                    .toolbar {
                        ToolbarItemGroup(placement: .topBarLeading) {
                            BackButton()
                        }
                    }
            }
            .navigationDestination(isPresented: $showCardManagement) {
                CardManagementView(onDisappear: {
                    Task { await cardConfiguration.reload() }
                })
                .navigationTitle("Dashboard Items")
                .toolbar {
                    ToolbarItemGroup(placement: .topBarLeading) {
                        BackButton()
                    }
                }
            }
        #endif
            .onAppear {
                environments.connect()
            }.onChangeCompat(of: scenePhase) { phase in
                guard phase == .active else {
                    return
                }
                environments.connect()
            }.onChangeCompat(of: profile.status) { status in
                guard status.isConnected else {
                    return
                }
                environments.connect()
            }.onReceive(environments.profileUpdate) { _ in
                Task {
                    await coordinator.reload()
                }
            }.onReceive(environments.selectedProfileUpdate) { _ in
                Task {
                    await coordinator.updateSelectedProfile()
                    if profile.status.isConnected {
                        await coordinator.reloadSystemProxy()
                    }
                }
            }
        #if os(tvOS)
            .task {
                for await state in Perceptions({
                    var state = ButtonVisibilityState()
                    state.update(profile: environments.extensionProfile, commandClient: environments.commandClient)
                    return state
                }) {
                    if state != buttonState {
                        buttonState = state
                    }
                }
            }
        #endif
    }

    private var overviewPage: some View {
        OverviewView(
            $coordinator.profileList,
            $coordinator.selectedProfileID,
            $coordinator.systemProxyAvailable,
            $coordinator.systemProxyEnabled,
            cardConfiguration: cardConfiguration
        )
    }

    #if os(tvOS)
        private var navigationButtons: some View {
            NavigationButtonsView(
                showGroupsButton: buttonState.showGroupsButton,
                showConnectionsButton: buttonState.showConnectionsButton,
                groupsCount: buttonState.groupsCount,
                connectionsCount: buttonState.connectionsCount,
                onGroupsTap: {
                    showGroups = true
                },
                onConnectionsTap: {
                    showConnections = true
                }
            )
        }
    #endif
}
