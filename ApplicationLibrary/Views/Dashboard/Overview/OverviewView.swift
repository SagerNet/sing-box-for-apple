import Foundation
import Libbox
import Library
import Perception
import SwiftUI

@MainActor
public struct OverviewView: View {
    @EnvironmentModel private var environments: ExtensionEnvironments
    @EnvironmentModel private var profile: ExtensionProfile
    @StateModel private var coordinator = OverviewViewModel()
    private let configuration: DashboardCardConfiguration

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
            Group {
                if configuration.isLoading {
                    ProgressView()
                } else {
                    DashboardCardGrid(cards: configuration.orderedEnabledCards.filter(shouldShowCard), content: cardView)
                        .environmentModel(environments.commandClient)
                }
            }
            .alert($coordinator.alert)
            .disabled(!Variant.screenshotMode && (!profile.status.isSwitchable || coordinator.reasserting))
        }
    }

    private func shouldShowCard(_ card: DashboardCard) -> Bool {
        switch card {
        case .clashMode:
            return (Variant.screenshotMode || profile.status.isConnected) && environments.commandClient.clashModeList.count > 1
        case .status, .connections, .uploadTraffic, .downloadTraffic:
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
        case .connections:
            ConnectionsCard()
        case .uploadTraffic:
            UploadTrafficCard()
        case .downloadTraffic:
            DownloadTrafficCard()
        case .httpProxy:
            HTTPProxyCard(
                systemProxyAvailable: $systemProxyAvailable,
                systemProxyEnabled: $systemProxyEnabled
            ) { enabled in
                await coordinator.setSystemProxyEnabled(enabled, profile: profile)
            }
        case .clashMode:
            ClashModeCard()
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
