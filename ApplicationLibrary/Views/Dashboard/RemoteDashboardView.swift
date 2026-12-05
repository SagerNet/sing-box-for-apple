import Library
import Perception
import SwiftUI

@MainActor
public struct RemoteDashboardView: View {
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentModel private var environments: ExtensionEnvironments
    private let commandClient: CommandClient
    private let cardConfiguration: DashboardCardConfiguration
    #if os(iOS)
        @Environment(\.tabBottomInset) private var bottomInset
    #endif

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
                    #if os(iOS)
                        if #available(iOS 17.0, *) {
                            ScrollView {
                                cardGrid
                                    .padding()
                                    .environment(\.tabBottomInset, 0)
                                    .environmentModel(commandClient)
                            }
                            .contentMargins(.bottom, bottomInset > 0 ? bottomInset : nil, for: .scrollContent)
                            .contentMargins(.bottom, bottomInset > 0 ? bottomInset : nil, for: .scrollIndicators)
                        } else {
                            ScrollView {
                                cardGrid
                                    .padding()
                                    .padding(.bottom, bottomInset)
                                    .environment(\.tabBottomInset, 0)
                                    .environmentModel(commandClient)
                            }
                        }
                    #else
                        ScrollView {
                            cardGrid
                                .padding()
                                .environmentModel(commandClient)
                        }
                    #endif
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
            .toolbar {
                ToolbarItemGroup(placement: .topBarLeading) {
                    NavigationButtonsView(
                        showGroupsButton: buttonState.showGroupsButton,
                        showConnectionsButton: buttonState.showConnectionsButton,
                        groupsCount: buttonState.groupsCount,
                        connectionsCount: buttonState.connectionsCount,
                        onGroupsTap: { showGroups = true },
                        onConnectionsTap: { showConnections = true }
                    )
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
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

    @ViewBuilder
    private var cardGrid: some View {
        let visibleCards = cardConfiguration.orderedEnabledCards.filter(shouldShowCard)
        let groupedCards = DashboardCard.groupIntoRows(visibleCards)

        VStack(spacing: 16) {
            ForEach(Array(groupedCards.enumerated()), id: \.offset) { _, group in
                if group.count == 2 {
                    HStack(spacing: 16) {
                        cardView(for: group[0])
                            .frame(maxWidth: .infinity)
                        cardView(for: group[1])
                            .frame(maxWidth: .infinity)
                    }
                } else {
                    cardView(for: group[0])
                }
            }
        }
    }

    private func shouldShowCard(_ card: DashboardCard) -> Bool {
        switch card {
        case .status, .connections, .uploadTraffic, .downloadTraffic, .clashMode:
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
