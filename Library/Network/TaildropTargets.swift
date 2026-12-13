import Foundation
import Libbox

public struct TaildropTargetPeer: Identifiable, Sendable {
    public let stableID: String
    public let name: String
    public let os: String

    public var id: String {
        stableID
    }
}

public struct TaildropTargetEndpoint: Identifiable, Sendable {
    public let endpointTag: String
    public let networkName: String
    public let peers: [TaildropTargetPeer]

    public var id: String {
        endpointTag
    }
}

public struct TaildropTargetList: Sendable {
    public let endpoints: [TaildropTargetEndpoint]
    public let hasRunningEndpoint: Bool
    public let hasSharingEndpoint: Bool
}

public enum TaildropTargets {
    public static func fetch() async throws -> TaildropTargetList {
        let session = SnapshotSession()
        defer {
            session.close()
        }
        return try await withCheckedThrowingContinuation { continuation in
            session.expect(continuation)
            Task.detached {
                do {
                    guard let subscription = try CommandTarget.standaloneClient().subscribeTailscaleStatus(session) else {
                        throw NSError(domain: "TaildropTargets", code: 0, userInfo: [
                            NSLocalizedDescriptionKey: "tailscale status subscription failed",
                        ])
                    }
                    session.attach(subscription)
                } catch {
                    session.finish(.failure(error))
                }
            }
        }
    }

    private final class SnapshotSession: TailscaleStatusHandler, @unchecked Sendable {
        private let access = NSLock()
        private var continuation: CheckedContinuation<TaildropTargetList, Error>?
        private var subscription: TailscaleStatusSubscription?
        private var finished = false

        func expect(_ newContinuation: CheckedContinuation<TaildropTargetList, Error>) {
            access.lock()
            defer { access.unlock() }
            continuation = newContinuation
        }

        func attach(_ newSubscription: TailscaleStatusSubscription) {
            access.lock()
            if finished {
                access.unlock()
                try? newSubscription.close()
                return
            }
            subscription = newSubscription
            access.unlock()
        }

        func finish(_ result: Result<TaildropTargetList, Error>) {
            access.lock()
            guard let pending = continuation else {
                access.unlock()
                return
            }
            continuation = nil
            finished = true
            access.unlock()
            pending.resume(with: result)
        }

        func close() {
            access.lock()
            let current = subscription
            subscription = nil
            finished = true
            access.unlock()
            try? current?.close()
        }

        func onStatusUpdate(_ status: TailscaleStatusUpdate) {
            finish(.success(Self.convert(status)))
        }

        func onError(_ message: String) {
            let text = message.isEmpty ? "tailscale status stream closed" : message
            finish(.failure(NSError(domain: "TaildropTargets", code: 0, userInfo: [
                NSLocalizedDescriptionKey: text,
            ])))
        }

        private static func convert(_ status: TailscaleStatusUpdate) -> TaildropTargetList {
            var endpoints: [TaildropTargetEndpoint] = []
            var hasRunningEndpoint = false
            var hasSharingEndpoint = false
            for endpoint in status.endpoints {
                guard endpoint.backendState == "Running" else { continue }
                hasRunningEndpoint = true
                guard endpoint.canShareFiles else { continue }
                hasSharingEndpoint = true
                let selfStableID = endpoint.hasLocalPeer ? endpoint.localPeer.stableID : nil
                var peers: [TaildropTargetPeer] = []
                for group in endpoint.userGroups {
                    for peer in group.peers {
                        guard peer.online, peer.canReceiveFiles, peer.stableID != selfStableID else { continue }
                        peers.append(TaildropTargetPeer(
                            stableID: peer.stableID,
                            name: displayName(peer),
                            os: peer.os
                        ))
                    }
                }
                guard !peers.isEmpty else { continue }
                endpoints.append(TaildropTargetEndpoint(
                    endpointTag: endpoint.endpointTag,
                    networkName: endpoint.networkName,
                    peers: peers
                ))
            }
            return TaildropTargetList(
                endpoints: endpoints,
                hasRunningEndpoint: hasRunningEndpoint,
                hasSharingEndpoint: hasSharingEndpoint
            )
        }

        private static func displayName(_ peer: TailscalePeer) -> String {
            let segment = peer.dnsName.split(separator: ".").first.map(String.init) ?? ""
            return segment.isEmpty ? peer.hostName : segment
        }
    }
}
