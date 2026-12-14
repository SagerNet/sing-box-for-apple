import Foundation
import Libbox
import Perception

@MainActor
@Perceptible
public final class Connection: Identifiable {
    public nonisolated let id: String
    private(set) var value: Libbox.Connection

    init(_ value: Libbox.Connection) {
        id = value.id
        self.value = value
    }

    func update(_ value: Libbox.Connection) {
        let previous = self.value
        if previous.closedAt != value.closedAt ||
            previous.uplink != value.uplink ||
            previous.downlink != value.downlink ||
            previous.uplinkTotal != value.uplinkTotal ||
            previous.downlinkTotal != value.downlinkTotal
        {
            self.value = value
        }
    }
}

extension Libbox.Connection {
    var createdDate: Date {
        Date(timeIntervalSince1970: Double(createdAt) / 1000)
    }

    var closedDate: Date? {
        closedAt > 0 ? Date(timeIntervalSince1970: Double(closedAt) / 1000) : nil
    }
}
