import Foundation
import Libbox
import Library
import Perception
import SwiftUI

public struct TailscalePeerData: Identifiable {
    public let id: String
    public let stableID: String
    public let hostName: String
    public let dnsName: String
    public let os: String
    public let tailscaleIPs: [String]
    public let sshHostKeys: [String]
    public let online: Bool
    public let exitNode: Bool
    public let exitNodeOption: Bool
    public let shareeNode: Bool
    public let expired: Bool
    public let active: Bool
    public let rxBytes: Int64
    public let txBytes: Int64
    public let keyExpiry: Int64
    public let lastSeen: Int64
    public let canReceiveFiles: Bool

    public var displayName: String {
        let segment = dnsName.split(separator: ".").first.map(String.init) ?? ""
        return segment.isEmpty ? hostName : segment
    }
}

public struct TailscaleUserGroupData: Identifiable {
    public let id: Int64
    public let loginName: String
    public let displayName: String
    public let profilePicURL: String
    public let peers: [TailscalePeerData]
}

public struct TailscaleEndpointData: Identifiable {
    public let id: String
    public let endpointTag: String
    public let backendState: String
    public let stateText: String
    public let authURL: String
    public let networkName: String
    public let magicDNSSuffix: String
    public let selfPeer: TailscalePeerData?
    public let exitNode: TailscalePeerData?
    public let userGroups: [TailscaleUserGroupData]
    public let keyAuth: Bool
    public let canShareFiles: Bool
    public let waitingFileCount: Int32
    public let receivingFileCount: Int32
    public let unreadFileCount: Int32

    public var pendingFileCount: Int {
        Int(waitingFileCount) + Int(receivingFileCount)
    }

    var isRunning: Bool {
        backendState == "Running"
    }

    func canSSH(_ peer: TailscalePeerData) -> Bool {
        isRunning && peer.online && !peer.sshHostKeys.isEmpty && !peer.tailscaleIPs.isEmpty
    }

    public var hasExitNodeCandidates: Bool {
        if exitNode != nil {
            return true
        }
        let selfStableID = selfPeer?.stableID
        return userGroups.contains { group in
            group.peers.contains { $0.exitNodeOption && $0.stableID != selfStableID }
        }
    }
}

@MainActor
@Perceptible
public final class TailscaleStatusViewModel: BaseViewModel {
    public var endpoints: [TailscaleEndpointData] = []
    public var isSubscribed = false

    @PerceptionIgnored public weak var peerStore: TailscaleSSHPeerStore?
    @PerceptionIgnored public weak var environments: ExtensionEnvironments?
    @PerceptionIgnored private var statusSubscription: TailscaleStatusSubscription?

    public func subscribe() {
        guard !isSubscribed else { return }
        isSubscribed = true

        let handler = StatusHandler(self)
        Task { [weak self] in
            do {
                let subscription = try await Task.detached {
                    try CommandTarget.standaloneClient().subscribeTailscaleStatus(handler)
                }.value
                guard let self, self.isSubscribed else {
                    try? subscription?.close()
                    return
                }
                self.statusSubscription = subscription
            } catch {
                guard let self else { return }
                self.isSubscribed = false
                self.endpoints = []
            }
        }
    }

    deinit {
        try? statusSubscription?.close()
    }

    public func cancel() {
        try? statusSubscription?.close()
        statusSubscription = nil
        isSubscribed = false
        endpoints = []
        peerStore?.sshPeers = []
        peerStore?.quickConnectPeerIDs = []
        setUnreadCount(0)
    }

    fileprivate func setUnreadCount(_ count: Int) {
        guard let environments, environments.taildropUnreadCount != count else { return }
        environments.taildropUnreadCount = count
    }

    public func endpoint(tag: String) -> TailscaleEndpointData? {
        endpoints.first { $0.endpointTag == tag }
    }

    public func setExitNode(endpointTag: String, stableID: String) async {
        do {
            try await Task.detached {
                try CommandTarget.standaloneClient().setTailscaleExitNode(endpointTag, stableID)
            }.value
        } catch {
            alert = AlertState(action: "set exit node", error: error)
        }
    }

    public func logout(endpointTag: String) async {
        do {
            try await Task.detached {
                try CommandTarget.standaloneClient().tailscaleLogout(endpointTag)
            }.value
        } catch {
            alert = AlertState(action: "logout", error: error)
        }
    }

    public func reauthenticate(endpointTag: String) async throws {
        try await Task.detached {
            try CommandTarget.standaloneClient().tailscaleReauthenticate(endpointTag)
        }.value
    }

    fileprivate func updateSSHPeersOnService(_ endpoints: [TailscaleEndpointData]) {
        var allSSHPeers: [TailscaleSSHPeerEntry] = []
        for endpoint in endpoints {
            for group in endpoint.userGroups {
                for peer in group.peers where endpoint.canSSH(peer) {
                    allSSHPeers.append(TailscaleSSHPeerEntry(
                        endpointTag: endpoint.endpointTag,
                        displayName: peer.displayName,
                        peerAddress: peer.tailscaleIPs.first!,
                        stableID: peer.stableID,
                        sshHostKeys: peer.sshHostKeys
                    ))
                }
            }
        }
        peerStore?.sshPeers = allSSHPeers
        Task {
            let qcSet = await SharedPreferences.tailscaleSSHQuickConnectPeers.get()
            peerStore?.quickConnectPeerIDs = qcSet
        }
    }

    private final class StatusHandler: TailscaleStatusHandler, @unchecked Sendable {
        private weak var viewModel: TailscaleStatusViewModel?

        init(_ viewModel: TailscaleStatusViewModel?) {
            self.viewModel = viewModel
        }

        func onStatusUpdate(_ status: TailscaleStatusUpdate) {
            let endpoints = Self.convertUpdate(status)
            DispatchQueue.main.async { [self] in
                guard let viewModel, viewModel.isSubscribed else { return }
                viewModel.endpoints = endpoints
                viewModel.updateSSHPeersOnService(endpoints)
                viewModel.setUnreadCount(endpoints.reduce(0) { $0 + Int($1.unreadFileCount) })
            }
        }

        func onError(_ message: String) {
            DispatchQueue.main.async { [self] in
                guard let viewModel, viewModel.isSubscribed else { return }
                viewModel.isSubscribed = false
                viewModel.statusSubscription = nil
                viewModel.endpoints = []
                viewModel.peerStore?.sshPeers = []
                viewModel.peerStore?.quickConnectPeerIDs = []
                viewModel.setUnreadCount(0)
                if !message.isEmpty {
                    viewModel.alert = AlertState(errorMessage: message)
                }
            }
        }

        private static func convertUpdate(_ status: TailscaleStatusUpdate) -> [TailscaleEndpointData] {
            status.endpoints.map(convertEndpoint)
        }

        private static func convertEndpoint(_ endpoint: TailscaleEndpointStatus) -> TailscaleEndpointData {
            TailscaleEndpointData(
                id: endpoint.endpointTag,
                endpointTag: endpoint.endpointTag,
                backendState: endpoint.backendState,
                stateText: endpoint.stateText,
                authURL: endpoint.backendState == "Stopped" ? "" : endpoint.authURL,
                networkName: endpoint.networkName,
                magicDNSSuffix: endpoint.magicDNSSuffix,
                selfPeer: endpoint.hasLocalPeer ? convertPeer(endpoint.localPeer) : nil,
                exitNode: endpoint.hasExitNode ? convertPeer(endpoint.exitNode) : nil,
                userGroups: endpoint.backendState == "Running" ? endpoint.userGroups.map(convertUserGroup) : [],
                keyAuth: endpoint.keyAuth,
                canShareFiles: endpoint.canShareFiles,
                waitingFileCount: endpoint.waitingFileCount,
                receivingFileCount: endpoint.receivingFileCount,
                unreadFileCount: endpoint.backendState == "Running" ? endpoint.unreadFileCount : 0
            )
        }

        private static func convertUserGroup(_ group: TailscaleUserGroup) -> TailscaleUserGroupData {
            TailscaleUserGroupData(
                id: group.userID,
                loginName: group.loginName,
                displayName: group.displayName,
                profilePicURL: group.profilePicURL,
                peers: group.peers.map(convertPeer)
            )
        }

        private static func convertPeer(_ peer: TailscalePeer) -> TailscalePeerData {
            TailscalePeerData(
                id: peer.dnsName.isEmpty ? peer.hostName : peer.dnsName,
                stableID: peer.stableID,
                hostName: peer.hostName,
                dnsName: peer.dnsName,
                os: peer.os,
                tailscaleIPs: peer.tailscaleIPs,
                sshHostKeys: peer.sshHostKeys,
                online: peer.online,
                exitNode: peer.exitNode,
                exitNodeOption: peer.exitNodeOption,
                shareeNode: peer.shareeNode,
                expired: peer.expired,
                active: peer.active,
                rxBytes: peer.rxBytes,
                txBytes: peer.txBytes,
                keyExpiry: peer.keyExpiry,
                lastSeen: peer.lastSeen,
                canReceiveFiles: peer.canReceiveFiles
            )
        }
    }
}
