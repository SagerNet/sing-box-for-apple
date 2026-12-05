import Libbox
import Library
import Perception
import SwiftUI

public struct ConnectionsCard: View {
    @EnvironmentModel private var commandClient: CommandClient

    public init() {}

    public var body: some View {
        WithPerceptionTracking {
            DashboardCardView(title: "") {
                VStack(alignment: .leading, spacing: 8) {
                    DashboardCardHeader(icon: "link.circle.fill", title: "Connections")
                    if Variant.screenshotMode {
                        DashboardCardLine(String(localized: "Inbound"), "34")
                        DashboardCardLine(String(localized: "Outbound"), "28")
                    } else if let message = commandClient.status {
                        DashboardCardLine(String(localized: "Inbound"), "\(message.connectionsIn)")
                        DashboardCardLine(String(localized: "Outbound"), "\(message.connectionsOut)")
                    } else {
                        DashboardCardLine(String(localized: "Inbound"), "...")
                        DashboardCardLine(String(localized: "Outbound"), "...")
                    }
                }
            }
        }
    }
}
