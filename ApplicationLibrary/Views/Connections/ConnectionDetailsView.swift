import Foundation
import Libbox
import SwiftUI

public struct ConnectionDetailsView: View {
    private let connection: Libbox.Connection
    public init(_ connection: Libbox.Connection) {
        self.connection = connection
    }

    public var body: some View {
        FormView {
            FormTextItem("State", connection.closedAt == 0 ? "Active" : "Closed")
            FormTextItem("Created At", connection.createdDate.myFormat)
            if let closedAt = connection.closedDate {
                FormTextItem("Closed At", closedAt.myFormat)
            }
            FormTextItem("Uplink", formatBytes(connection.uplinkTotal))
            FormTextItem("Downlink", formatBytes(connection.downlinkTotal))
            Section("Metadata") {
                FormTextItem("Inbound", connection.inbound)
                FormTextItem("Inbound Type", connection.inboundType)
                FormTextItem("IP Version", "\(connection.ipVersion)")
                FormTextItem("Network", connection.network.uppercased())
                FormTextItem("Source", connection.source)
                FormTextItem("Destination", connection.destination)
                if !connection.domain.isEmpty {
                    FormTextItem("Domain", connection.domain)
                }
                if !connection.protocol.isEmpty {
                    FormTextItem("Protocol", connection.protocol)
                }
                if !connection.user.isEmpty {
                    FormTextItem("User", connection.user)
                }
                if !connection.fromOutbound.isEmpty {
                    FormTextItem("From Outbound", connection.fromOutbound)
                }
                if !connection.rule.isEmpty {
                    FormTextItem("Match Rule", connection.rule)
                }
                FormTextItem("Outbound", connection.outbound)
                FormTextItem("Outbound Type", connection.outboundType)
                if connection.chain.count > 1 {
                    FormTextItem("Chain", connection.chain.reversed().joined(separator: "/"))
                }
            }
        }
        .navigationTitle("Connection")
    }
}
