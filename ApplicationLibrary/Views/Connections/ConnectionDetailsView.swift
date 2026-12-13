import Foundation
import Libbox
import Library
import SwiftUI

public struct ConnectionDetailsView: View {
    private let connection: LibboxConnection
    public init(_ connection: LibboxConnection) {
        self.connection = connection
    }

    public var body: some View {
        FormView {
            FormTextItem("State", connection.closedAt == 0 ? "Active" : "Closed")
            FormTextItem("Created At", connection.createdDate.myFormat)
            if let closedAt = connection.closedDate {
                FormTextItem("Closed At", closedAt.myFormat)
            }
            FormTextItem("Uplink", LibboxFormatBytes(connection.uplinkTotal))
            FormTextItem("Downlink", LibboxFormatBytes(connection.downlinkTotal))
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
                let chain = connection.chain()!.toArray()
                if chain.count > 1 {
                    FormTextItem("Chain", chain.reversed().joined(separator: "/"))
                }
            }
        }
        .navigationTitle("Connection")
    }
}
