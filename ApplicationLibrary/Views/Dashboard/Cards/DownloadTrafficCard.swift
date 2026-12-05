import Libbox
import Library
import Perception
import SwiftUI

public struct DownloadTrafficCard: View {
    @EnvironmentModel private var commandClient: CommandClient

    public init() {}

    public var body: some View {
        WithPerceptionTracking {
            DashboardCardView(title: "") {
                VStack(alignment: .leading, spacing: 8) {
                    DashboardCardHeader(icon: "arrow.down.circle.fill", title: "Download")

                    if Variant.screenshotMode {
                        Text(verbatim: "249 MB/s")
                            .font(.title2)
                            .fontWeight(.medium)
                        Text(verbatim: "5.6 GB")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    } else if let message = commandClient.status, message.trafficAvailable {
                        Text(verbatim: "\(LibboxFormatBytes(message.downlink))/s")
                            .font(.title2)
                            .fontWeight(.medium)
                        Text(LibboxFormatBytes(message.downlinkTotal))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    } else {
                        Text(verbatim: "...")
                            .font(.title2)
                            .fontWeight(.medium)
                        Text(verbatim: "...")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }

                    TrafficLineChart(
                        data: commandClient.downlinkHistory,
                        lineColor: .primary
                    )
                }
            }
        }
    }
}
