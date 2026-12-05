import Foundation
import Libbox
import Library
import Perception
import SwiftUI

@MainActor
public struct OverviewView: View {
    @EnvironmentModel private var environments: ExtensionEnvironments
    @EnvironmentModel private var profile: ExtensionProfile
    @State private var coordinator = OverviewViewModel()
    private let configuration: DashboardCardConfiguration
    #if os(iOS)
        @Environment(\.tabBottomInset) private var bottomInset
    #endif

    @Binding private var profileList: [ProfilePreview]
    @Binding private var selectedProfileID: Int64
    @Binding private var systemProxyAvailable: Bool
    @Binding private var systemProxyEnabled: Bool

    public init(
        _ profileList: Binding<[ProfilePreview]>,
        _ selectedProfileID: Binding<Int64>,
        _ systemProxyAvailable: Binding<Bool>,
        _ systemProxyEnabled: Binding<Bool>,
        cardConfiguration: DashboardCardConfiguration
    ) {
        _profileList = profileList
        _selectedProfileID = selectedProfileID
        _systemProxyAvailable = systemProxyAvailable
        _systemProxyEnabled = systemProxyEnabled
        configuration = cardConfiguration
    }

    public var body: some View {
        WithPerceptionTracking {
            @Bindable var coordinator = coordinator
            Group {
                if configuration.isLoading {
                    ProgressView()
                } else {
                    #if os(iOS)
                        if #available(iOS 17.0, *) {
                            ScrollView {
                                cardGrid
                                    .padding()
                                    .environment(\.tabBottomInset, 0)
                            }
                            .contentMargins(.bottom, bottomInset > 0 ? bottomInset : nil, for: .scrollContent)
                            .contentMargins(.bottom, bottomInset > 0 ? bottomInset : nil, for: .scrollIndicators)
                        } else {
                            ScrollView {
                                cardGrid
                                    .padding()
                                    .padding(.bottom, bottomInset)
                                    .environment(\.tabBottomInset, 0)
                            }
                        }
                    #else
                        ScrollView {
                            cardGrid
                                .padding()
                        }
                    #endif
                }
            }
            .alert($coordinator.alert)
            .disabled(!Variant.screenshotMode && (!profile.status.isSwitchable || coordinator.reasserting))
        }
    }

    @ViewBuilder
    private var cardGrid: some View {
        let visibleCards = configuration.orderedEnabledCards.filter(shouldShowCard)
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
            return Variant.screenshotMode || profile.status.isConnected
        case .httpProxy:
            return (Variant.screenshotMode || profile.status.isConnectedStrict) && systemProxyAvailable
        case .profile:
            return true
        }
    }

    @ViewBuilder
    private func cardView(for card: DashboardCard) -> some View {
        switch card {
        case .status:
            StatusCard()
                .environmentModel(environments.commandClient)
        case .connections:
            ConnectionsCard()
                .environmentModel(environments.commandClient)
        case .uploadTraffic:
            UploadTrafficCard()
                .environmentModel(environments.commandClient)
        case .downloadTraffic:
            DownloadTrafficCard()
                .environmentModel(environments.commandClient)
        case .httpProxy:
            HTTPProxyCard(
                systemProxyAvailable: $systemProxyAvailable,
                systemProxyEnabled: $systemProxyEnabled
            ) { enabled in
                await coordinator.setSystemProxyEnabled(enabled, profile: profile)
            }
        case .clashMode:
            ClashModeCard()
                .environmentModel(environments.commandClient)
        case .profile:
            ProfileCard(
                profileList: $profileList,
                selectedProfileID: Binding(
                    get: { selectedProfileID },
                    set: { newID in
                        coordinator.reasserting = true
                        Task {
                            await coordinator.switchProfile(newID, profile: profile, environments: environments)
                        }
                    }
                )
            )
        }
    }
}
