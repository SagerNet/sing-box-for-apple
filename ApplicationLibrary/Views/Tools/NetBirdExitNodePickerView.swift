import Libbox
import Library
import Perception
import SwiftUI

@MainActor
struct NetBirdExitNodePickerView: View {
    let viewModel: NetBirdStatusViewModel

    @State private var searchText = ""
    @State private var alert: AlertState?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        WithPerceptionTracking {
            List {
                if let endpoint = viewModel.endpoint, endpoint.hasLocalPeer {
                    content(endpoint)
                }
            }
            #if os(iOS)
            .searchable(text: $searchText, placement: .navigationBarDrawer(displayMode: .always))
            #else
            .searchable(text: $searchText)
            #endif
            .navigationTitle("Exit Node")
            .alert($alert)
            .onChangeCompat(of: viewModel.endpoint?.selfPeer == nil) { shouldDismiss in
                if shouldDismiss {
                    dismiss()
                }
            }
        }
    }

    @ViewBuilder
    private func content(_ endpoint: NetBirdEndpointStatus) -> some View {
        let peers = viewModel.peers.filter(\.exitNodeOption)
        Section {
            row(.default, in: endpoint) {
                Text("Default")
                    .foregroundStyle(.foreground)
                caption(endpoint.exitNode.defaultExitNode)
            }
            row(.disabled, in: endpoint) {
                Text("Disabled")
                    .foregroundStyle(.foreground)
            }
            if isSelectionMissing(endpoint, peers: peers) {
                row(endpoint.exitNode.selection, in: endpoint) {
                    title(endpoint.exitNodeSelectionName)
                }
            }
        }
        let matchedNetworks = endpoint.exitNodes.filter { matchesSearch($0.id) }
        if !matchedNetworks.isEmpty {
            Section("Networks") {
                ForEach(matchedNetworks, id: \.id) { network in
                    row(.network(network.id), in: endpoint) {
                        title(network.id)
                        activeCaption(endpoint.exitNode) { $0.networkID == network.id }
                    }
                }
            }
        }
        let matchedPeers = peers.filter { matchesSearch($0.displayName) }
        if !matchedPeers.isEmpty {
            Section("Devices") {
                ForEach(matchedPeers, id: \.publicKey) { peer in
                    row(.peer(peer.publicKey), in: endpoint, peer: peer) {
                        title(peer.displayName)
                        caption(peer.netBirdIPs.first ?? "")
                        activeCaption(endpoint.exitNode) { $0.publicKey == peer.publicKey }
                    }
                }
            }
        }
    }

    private func isSelectionMissing(_ endpoint: NetBirdEndpointStatus, peers: [NetBirdPeer]) -> Bool {
        let selection = endpoint.exitNode.selection
        return switch selection.mode {
        case NetBirdExitNodeNetwork: !endpoint.exitNodes.contains { $0.id == selection.networkID }
        case NetBirdExitNodePeer: !peers.contains { $0.publicKey == selection.publicKey }
        default: false
        }
    }

    private func matchesSearch(_ name: String) -> Bool {
        searchText.isEmpty || name.localizedCaseInsensitiveContains(searchText)
    }

    private func row(
        _ selection: NetBirdExitNodeSelection,
        in endpoint: NetBirdEndpointStatus,
        peer: NetBirdPeer? = nil,
        @ViewBuilder label: () -> some View
    ) -> some View {
        let isSelected = endpoint.exitNode.selection.matches(selection)
        return Button {
            select(selection)
        } label: {
            HStack {
                if let peer {
                    NetBirdConnectionIndicator(peer: peer, size: 8)
                }
                VStack(alignment: .leading, spacing: 4) {
                    label()
                    if isSelected, !endpoint.exitNode.error.isEmpty {
                        Text(endpoint.exitNode.error)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }
                Spacer()
                if isSelected {
                    Image(systemName: "checkmark")
                        .foregroundStyle(Color.accentColor)
                }
            }
            .contentShape(Rectangle())
        }
        #if os(macOS)
        .buttonStyle(.plain)
        #endif
    }

    private func title(_ text: String) -> some View {
        Text(text)
            .foregroundStyle(.foreground)
            .lineLimit(1)
    }

    @ViewBuilder
    private func caption(_ text: String) -> some View {
        if !text.isEmpty {
            Text(text)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private func activeCaption(_ exitNode: NetBirdExitNodeStatus, _ predicate: (NetBirdActiveExitNode) -> Bool) -> some View {
        let families = exitNode.active.filter { predicate($0.node) }.map(\.family)
        if !families.isEmpty {
            HStack(spacing: 4) {
                Text("Active")
                Text(verbatim: "(\(families.joined(separator: ", ")))")
            }
            .font(.caption)
            .foregroundStyle(.green)
        }
    }

    private func select(_ selection: NetBirdExitNodeSelection) {
        Task {
            do {
                try await viewModel.setExitNode(selection)
                dismiss()
            } catch {
                alert = AlertState(action: "set exit node", error: error)
            }
        }
    }
}
