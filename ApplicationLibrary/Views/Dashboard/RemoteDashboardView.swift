import Combine
import Library
import SwiftUI

@MainActor
public struct RemoteDashboardView: View {
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentObject private var environments: ExtensionEnvironments
    private let commandClient: CommandClient
    @ObservedObject private var cardConfiguration: DashboardCardConfiguration
    @State private var isConnected = false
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
        _cardConfiguration = ObservedObject(wrappedValue: cardConfiguration)
    }

    public var body: some View {
        Group {
            if isConnected {
                #if os(iOS)
                    if #available(iOS 17.0, *) {
                        ScrollView {
                            cardGrid
                                .padding()
                                .environment(\.tabBottomInset, 0)
                                .environmentObject(commandClient)
                        }
                        .contentMargins(.bottom, bottomInset > 0 ? bottomInset : nil, for: .scrollContent)
                        .contentMargins(.bottom, bottomInset > 0 ? bottomInset : nil, for: .scrollIndicators)
                    } else {
                        ScrollView {
                            cardGrid
                                .padding()
                                .padding(.bottom, bottomInset)
                                .environment(\.tabBottomInset, 0)
                                .environmentObject(commandClient)
                        }
                    }
                #else
                    ScrollView {
                        cardGrid
                            .padding()
                            .environmentObject(commandClient)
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
        .onReceive(commandClient.$isConnected.combineLatest(commandClient.$isReconnecting).map { $0 && !$1 }) { newValue in
            if isConnected != newValue {
                isConnected = newValue
            }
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
        .onReceive(commandClient.$groups) { _ in
            updateButtonVisibility()
        }
        .onReceive(commandClient.$isConnected) { _ in
            updateButtonVisibility()
        }
        .onAppear {
            updateButtonVisibility()
        }
        #endif
    }

    #if os(tvOS)
        private func updateButtonVisibility() {
            var newState = buttonState
            newState.update(remoteClient: commandClient)
            if newState != buttonState {
                buttonState = newState
            }
        }
    #endif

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
