import Foundation
import Libbox
import Perception

@MainActor
@Perceptible
public final class Connection: Identifiable {
    public nonisolated let id: String
    private(set) var value: LibboxConnection

    init(id: String, value: LibboxConnection) {
        self.id = id
        self.value = value
    }

    func update(_ value: LibboxConnection) {
        let previous = self.value
        guard previous.closedAt == 0 else { return }
        if value.closedAt != 0 ||
            previous.uplink != value.uplink ||
            previous.downlink != value.downlink ||
            previous.uplinkTotal != value.uplinkTotal ||
            previous.downlinkTotal != value.downlinkTotal
        {
            self.value = value
        }
    }
}

extension LibboxConnection {
    var createdDate: Date {
        Date(timeIntervalSince1970: Double(createdAt) / 1000)
    }

    var closedDate: Date? {
        closedAt > 0 ? Date(timeIntervalSince1970: Double(closedAt) / 1000) : nil
    }
}

struct ConnectionSearchTerm {
    private let field: String?
    private let value: String

    init(_ term: String) {
        let parts = term.components(separatedBy: ":")
        if parts.count == 2 {
            field = parts[0]
            value = parts[1]
        } else {
            field = nil
            value = term
        }
    }

    func matches(_ connection: LibboxConnection) -> Bool {
        switch field {
        case "network":
            return connection.network == value
        case "inbound":
            return connection.inbound.contains(value)
        case "inbound.type":
            return connection.inboundType == value
        case "source":
            return connection.source.contains(value)
        case "destination":
            return connection.destination.contains(value)
        case nil:
            return connection.destination.contains(value) || connection.domain.contains(value)
        default:
            return false
        }
    }
}
