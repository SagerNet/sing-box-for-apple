import Foundation
import Libbox
import Library
import Perception
import SwiftUI

extension NetBirdPeer {
    var displayName: String {
        hostName.isEmpty ? netBirdIPs.first ?? publicKey : hostName
    }

    var connectionText: String {
        if expired {
            return String(localized: "Expired")
        }
        return switch connection {
        case "connected" where relayed: String(localized: "Relayed connection")
        case "connected": String(localized: "Direct connection")
        case "connecting": String(localized: "Connecting...")
        case "idle": String(localized: "Idle")
        default: String(localized: "Not Connected")
        }
    }

    var connectionSymbol: String {
        connection == "idle" ? "circle" : "circle.fill"
    }

    var connectionColor: Color {
        if expired {
            return .red
        }
        return switch connection {
        case "connected": relayed ? .orange : .green
        case "connecting": .yellow
        default: Color(.systemGray)
        }
    }

    fileprivate var sortOrder: Int {
        switch connection {
        case "connected": 0
        case "connecting", "idle": 1
        default: 2
        }
    }
}

extension NetBirdExitNodeSelection {
    static let `default` = NetBirdExitNodeSelection(mode: NetBirdExitNodeDefault, networkID: "", publicKey: "")
    static let disabled = NetBirdExitNodeSelection(mode: NetBirdExitNodeDisabled, networkID: "", publicKey: "")

    static func network(_ networkID: String) -> NetBirdExitNodeSelection {
        NetBirdExitNodeSelection(mode: NetBirdExitNodeNetwork, networkID: networkID, publicKey: "")
    }

    static func peer(_ publicKey: String) -> NetBirdExitNodeSelection {
        NetBirdExitNodeSelection(mode: NetBirdExitNodePeer, networkID: "", publicKey: publicKey)
    }

    func matches(_ other: NetBirdExitNodeSelection) -> Bool {
        mode == other.mode && networkID == other.networkID && publicKey == other.publicKey
    }
}

extension NetBirdExitNodeStatus {
    var active: [(family: String, node: NetBirdActiveExitNode)] {
        var result: [(String, NetBirdActiveExitNode)] = []
        if hasIPv4 {
            result.append(("IPv4", iPv4))
        }
        if hasIPv6 {
            result.append(("IPv6", iPv6))
        }
        return result
    }
}

extension NetBirdEndpointStatus {
    var canLogin: Bool {
        !registered && status.state == "error"
    }

    var selfPeer: NetBirdPeer? {
        hasLocalPeer ? localPeer : nil
    }

    var hasExitNodeOptions: Bool {
        !exitNodes.isEmpty || !exitNode.defaultExitNode.isEmpty || ![NetBirdExitNodeDefault, NetBirdExitNodeDisabled].contains(exitNode.selection.mode)
    }

    var exitNodeText: String {
        let active = exitNode.active.map { peerName($0.node.publicKey) }
        if !active.isEmpty {
            return active.reduce(into: [String]()) { names, name in
                if !names.contains(name) {
                    names.append(name)
                }
            }.joined(separator: ", ")
        }
        if exitNode.selection.mode == NetBirdExitNodeDisabled {
            return String(localized: "Disabled")
        }
        if !exitNode.error.isEmpty {
            return String(localized: "Unavailable")
        }
        if exitNode.selection.mode == NetBirdExitNodeDefault, exitNode.defaultExitNode.isEmpty {
            return String(localized: "Default")
        }
        guard status.state == "connected" else {
            return exitNodeSelectionName
        }
        return String(localized: "Not Connected")
    }

    var exitNodeSelectionName: String {
        switch exitNode.selection.mode {
        case NetBirdExitNodeNetwork: exitNode.selection.networkID
        case NetBirdExitNodePeer: peerName(exitNode.selection.publicKey)
        default: exitNode.defaultExitNode
        }
    }

    private func peerName(_ publicKey: String) -> String {
        peers.first { $0.publicKey == publicKey }?.displayName ?? publicKey
    }
}

@MainActor
@Perceptible
final class NetBirdStatusViewModel {
    let endpointTag: String
    private(set) var endpoint: NetBirdEndpointStatus?
    private(set) var peers: [NetBirdPeer] = []
    private(set) var subscriptionFailure: String?
    private var pendingNetworks: [String: Bool] = [:]
    @PerceptionIgnored private var subscription: NetBirdStatusSubscription?
    @PerceptionIgnored private var handler: StatusHandler?

    init(endpointTag: String) {
        self.endpointTag = endpointTag
    }

    deinit {
        try? subscription?.close()
    }

    func subscribe() {
        guard handler == nil else { return }
        let handler = StatusHandler(self)
        self.handler = handler
        Task { [weak self, endpointTag] in
            do {
                let subscription = try await Task.detached {
                    try CommandTarget.standaloneClient().subscribeNetBirdStatus(endpointTag, handler)
                }.value
                guard let self, self.handler === handler else {
                    try? subscription?.close()
                    return
                }
                self.subscription = subscription
            } catch {
                guard let self, self.handler === handler else { return }
                cancel()
                subscriptionFailure = error.localizedDescription
            }
        }
    }

    private func cancel() {
        handler = nil
        try? subscription?.close()
        subscription = nil
        endpoint = nil
        peers = []
        pendingNetworks = [:]
    }

    func setExitNode(_ selection: NetBirdExitNodeSelection) async throws {
        try await Task.detached { [endpointTag] in
            try CommandTarget.standaloneClient().setNetBirdExitNode(endpointTag, selection)
        }.value
    }

    func isNetworkEnabled(_ network: NetBirdNetwork) -> Bool {
        pendingNetworks[network.id] ?? network.enabled
    }

    func setNetwork(_ networkID: String, enabled: Bool) async throws {
        pendingNetworks[networkID] = enabled
        do {
            try await Task.detached { [endpointTag] in
                try CommandTarget.standaloneClient().setNetBirdNetworks(endpointTag, [networkID], enabled)
            }.value
        } catch {
            pendingNetworks[networkID] = nil
            throw error
        }
    }

    func login() async throws {
        try await Task.detached { [endpointTag] in
            try CommandTarget.standaloneClient().netBirdLogin(endpointTag)
        }.value
    }

    func logout() async throws {
        try await Task.detached { [endpointTag] in
            try CommandTarget.standaloneClient().netBirdLogout(endpointTag)
        }.value
    }

    private final class StatusHandler: NetBirdStatusHandler, @unchecked Sendable {
        private weak var viewModel: NetBirdStatusViewModel?

        init(_ viewModel: NetBirdStatusViewModel) {
            self.viewModel = viewModel
        }

        func onStatusUpdate(_ status: NetBirdEndpointStatus) {
            let peers = status.peers.sorted { ($0.sortOrder, $0.displayName) < ($1.sortOrder, $1.displayName) }
            DispatchQueue.main.async { [self] in
                guard let viewModel, viewModel.handler === self else { return }
                viewModel.endpoint = status
                viewModel.peers = peers
                viewModel.pendingNetworks = viewModel.pendingNetworks.filter { networkID, enabled in
                    status.networks.contains { $0.id == networkID && $0.enabled != enabled }
                }
            }
        }

        func onError(_ message: String) {
            DispatchQueue.main.async { [self] in
                guard let viewModel, viewModel.handler === self else { return }
                viewModel.cancel()
                viewModel.subscriptionFailure = message
            }
        }
    }
}
