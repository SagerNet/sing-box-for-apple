import Library
import Perception
import SwiftUI

@MainActor
public struct RemoteDashboardView: View {
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentModel private var environments: ExtensionEnvironments
    private let commandClient: CommandClient
    private let cardConfiguration: DashboardCardConfiguration

    #if os(tvOS)
        @State private var showCardManagement = false
        @State private var showRemoteControl = false
        @State private var showGroups = false
        @State private var showConnections = false
        @State private var buttonState = ButtonVisibilityState()
    #endif

    public init(commandClient: CommandClient, cardConfiguration: DashboardCardConfiguration) {
        self.commandClient = commandClient
        self.cardConfiguration = cardConfiguration
    }

    public var body: some View {
        WithPerceptionTracking {
            Group {
                if commandClient.isConnected, !commandClient.isReconnecting {
                    DashboardCardGrid(cards: cardConfiguration.orderedEnabledCards.filter(shouldShowCard), content: cardView)
                        .environmentModel(commandClient)
                } else {
                    ProgressView()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .onAppear {
                environments.connect()
            }
            .onChangeCompat(of: scenePhase) { phase in
                guard phase == .active else {
                    return
                }
                environments.connect()
            }
            #if os(tvOS)
            .safeAreaInset(edge: .top, spacing: 16) {
                HStack(spacing: 16) {
                    NavigationButtonsView(
                        showGroupsButton: buttonState.showGroupsButton,
                        showConnectionsButton: buttonState.showConnectionsButton,
                        groupsCount: buttonState.groupsCount,
                        connectionsCount: buttonState.connectionsCount,
                        onGroupsTap: { showGroups = true },
                        onConnectionsTap: { showConnections = true }
                    )
                    Spacer()
                    Button {
                        showCardManagement = true
                    } label: {
                        Image(systemName: "square.grid.2x2")
                    }
                    Button {
                        showRemoteControl = true
                    } label: {
                        Image(systemName: "antenna.radiowaves.left.and.right")
                    }
                    Button {
                        environments.exitRemoteControl()
                    } label: {
                        Image(systemName: "antenna.radiowaves.left.and.right.slash")
                    }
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
            .navigationDestination(isPresented: $showRemoteControl) {
                RemoteControlView()
                    .toolbar {
                        ToolbarItemGroup(placement: .topBarLeading) {
                            BackButton()
                        }
                    }
            }
            .task {
                for await state in Perceptions({
                    var state = ButtonVisibilityState()
                    state.update(remoteClient: commandClient)
                    return state
                }) {
                    if state != buttonState {
                        buttonState = state
                    }
                }
            }
            #endif
        }
    }

    private func shouldShowCard(_ card: DashboardCard) -> Bool {
        switch card {
        case .clashMode:
            return commandClient.clashModeList.count > 1
        case .status, .connections, .uploadTraffic, .downloadTraffic:
            return true
        case .httpProxy, .profile:
            return false
        }
    }

    @ViewBuilder
    private func cardView(for card: DashboardCard) -> some View {
        switch card {
        case .status:
            StatusCard()
        case .connections:
            ConnectionsCard()
        case .uploadTraffic:
            UploadTrafficCard()
        case .downloadTraffic:
            DownloadTrafficCard()
        case .clashMode:
            ClashModeCard()
        case .httpProxy, .profile:
            EmptyView()
        }
    }
}
