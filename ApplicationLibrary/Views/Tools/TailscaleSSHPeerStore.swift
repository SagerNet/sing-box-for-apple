import Library
import Perception
import SwiftUI

@MainActor
@Perceptible
public final class TailscaleSSHPeerStore {
    public var sshPeers: [TailscaleSSHPeerEntry] = []
    public var quickConnectPeerIDs: Set<String> = []

    public var quickConnectPeers: [TailscaleSSHPeerEntry] {
        sshPeers.filter { quickConnectPeerIDs.contains($0.stableID) }
    }

    public init() {}
}
