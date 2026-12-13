import Libbox
import Library
import Perception
import SwiftUI

@MainActor
public struct ConnectionView: View {
    private let connection: Connection
    public init(_ connection: Connection) {
        self.connection = connection
    }

    @State private var alert: AlertState?

    public var body: some View {
        WithPerceptionTracking {
            let value = connection.value
            FormNavigationLink {
                ConnectionDetailsView(value)
            } label: {
                ConnectionLabel(connection: value)
                #if os(macOS)
                    .padding(.vertical, 10)
                    .contentShape(Rectangle())
                #endif
            }
            #if os(macOS)
            .buttonStyle(.plain)
            #endif
            .alert($alert)
            .contextMenu {
                if value.closedAt == 0 {
                    Button("Close", role: .destructive) {
                        Task {
                            await closeConnection()
                        }
                    }
                }
            }
        }
    }

    private nonisolated func closeConnection() async {
        do {
            try await CommandTarget.standaloneClient().closeConnection(connection.id)
        } catch {
            await MainActor.run {
                alert = AlertState(action: "close connection", error: error)
            }
        }
    }
}

private struct ConnectionLabel: View {
    let connection: LibboxConnection

    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter
    }()

    var body: some View {
        VStack(alignment: .leading) {
            HStack {
                Text(verbatim: "\(connection.network.uppercased()) \(connection.displayDestination())")
                Spacer()
                if connection.closedAt == 0 {
                    Text("Active").foregroundStyle(.green)
                } else {
                    Text("Closed").foregroundStyle(.red)
                }
            }
            .font(.caption2.monospaced().bold())
            .padding(.bottom, 4)
            HStack {
                if connection.closedAt > 0 {
                    VStack(alignment: .leading) {
                        Text(verbatim: "↑ \(LibboxFormatBytes(connection.uplinkTotal))")
                        Text(verbatim: "↓ \(LibboxFormatBytes(connection.downlinkTotal))")
                    }
                    .font(.caption2)
                    VStack(alignment: .leading) {
                        Text(Self.timeFormatter.string(from: connection.createdDate))
                        Text(LibboxFormatDuration(connection.closedAt - connection.createdAt))
                    }
                } else {
                    VStack(alignment: .leading) {
                        Text(verbatim: "↑ \(LibboxFormatBytes(connection.uplink))/s")
                        Text(verbatim: "↓ \(LibboxFormatBytes(connection.downlink))/s")
                    }
                    .font(.caption2)
                    VStack(alignment: .leading) {
                        Text(LibboxFormatBytes(connection.uplinkTotal))
                        Text(LibboxFormatBytes(connection.downlinkTotal))
                    }
                }
                Spacer()
                VStack(alignment: .trailing) {
                    Text(connection.inboundType + "/" + connection.inbound)
                    Text(connection.closedAt == 0 ? connection.chain()!.next() : connection.chain()!.toArray().reversed().joined(separator: "/"))
                }
            }
            .font(.caption2.monospaced())
        }
    }
}
