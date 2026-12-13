import Libbox
import Library
import Perception
import SwiftUI

public struct UploadTrafficCard: View {
    @EnvironmentModel private var commandClient: Library.CommandClient

    public init() {}

    public var body: some View {
        WithPerceptionTracking {
            VStack(alignment: .leading, spacing: 8) {
                DashboardCardHeader(icon: "arrow.up.circle.fill", title: "Upload")

                if Variant.screenshotMode {
                    Text(verbatim: "38 B/s")
                        .font(.title2)
                        .fontWeight(.medium)
                    Text(verbatim: "52 MB")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } else if let message = commandClient.status, message.trafficAvailable {
                    Text(verbatim: "\(formatBytes(message.uplink))/s")
                        .font(.title2)
                        .fontWeight(.medium)
                    Text(formatBytes(message.uplinkTotal))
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
                    data: commandClient.uplinkHistory,
                    lineColor: .primary
                )
            }
        }
    }
}
