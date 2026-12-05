import Libbox
import Library
import Perception
import SwiftUI

public struct StatusCard: View {
    @EnvironmentModel private var commandClient: CommandClient

    public init() {}

    public var body: some View {
        WithPerceptionTracking {
            DashboardCardView(title: "") {
                VStack(alignment: .leading, spacing: 8) {
                    DashboardCardHeader(icon: "info.circle.fill", title: "Status")
                    if Variant.screenshotMode {
                        DashboardCardLine(String(localized: "Memory"), "6.4 MB")
                        DashboardCardLine(String(localized: "Goroutines"), "89")
                    } else if let message = commandClient.status {
                        DashboardCardLine(String(localized: "Memory"), LibboxFormatMemoryBytes(message.memory))
                        DashboardCardLine(String(localized: "Goroutines"), "\(message.goroutines)")
                    } else {
                        DashboardCardLine(String(localized: "Memory"), "...")
                        DashboardCardLine(String(localized: "Goroutines"), "...")
                    }
                }
            }
        }
    }
}
