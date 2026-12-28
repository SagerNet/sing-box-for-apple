import Libbox
import Library
import Perception
import SwiftUI

@MainActor
struct NetBirdEndpointView: View {
    let vpnViewModel: VPNStatusViewModel
    let endpointTag: String
    @Environment(\.dismiss) private var dismiss
    @StateModel private var viewModel: NetBirdStatusViewModel
    @State private var alert: AlertState?

    init(vpnViewModel: VPNStatusViewModel, endpointTag: String) {
        self.vpnViewModel = vpnViewModel
        self.endpointTag = endpointTag
        _viewModel = StateModel(wrappedValue: NetBirdStatusViewModel(endpointTag: endpointTag))
    }

    var body: some View {
        WithPerceptionTracking {
            let discovered = vpnViewModel.endpoint(tag: endpointTag)
            FormView {
                if let endpoint = viewModel.endpoint {
                    VPNEndpointSections(viewModel: vpnViewModel, status: endpoint.status, alert: $alert) {
                        if endpoint.canLogin {
                            FormButton {
                                Task {
                                    do {
                                        try await viewModel.login()
                                    } catch {
                                        alert = AlertState(action: "log in", error: error)
                                    }
                                }
                            } label: {
                                Label("Log in", systemImage: "key")
                            }
                        }
                        if let selfPeer = endpoint.selfPeer {
                            managementLinks(endpoint, selfPeer: selfPeer)
                        }
                    }
                    if !viewModel.peers.isEmpty {
                        Section("Devices") {
                            ForEach(viewModel.peers, id: \.publicKey) { peer in
                                peerLink(peer)
                            }
                        }
                    }
                }
            }
            .navigationTitle(discovered.map(vpnViewModel.title(for:)) ?? "")
            .alert($alert)
            .onAppear {
                viewModel.subscribe()
            }
            .onChangeCompat(of: viewModel.subscriptionFailure) { failure in
                if let failure {
                    var error = AlertState(errorMessage: failure)
                    error.onDismiss = { dismiss() }
                    alert = error
                }
            }
            .onChangeCompat(of: discovered == nil) { isNil in
                if isNil {
                    dismiss()
                }
            }
        }
    }

    @ViewBuilder
    private func managementLinks(_ endpoint: NetBirdEndpointStatus, selfPeer: NetBirdPeer) -> some View {
        FormNavigationLink {
            NetBirdPeerView(viewModel: viewModel, publicKey: selfPeer.publicKey)
        } label: {
            linkLabel("This Device", systemImage: "laptopcomputer", value: selfPeer.displayName)
        }
        if endpoint.hasExitNodeOptions {
            FormNavigationLink {
                NetBirdExitNodePickerView(viewModel: viewModel)
            } label: {
                linkLabel("Exit Node", systemImage: "arrow.triangle.turn.up.right.diamond", value: endpoint.exitNodeText)
            }
        }
        if !endpoint.networks.isEmpty {
            FormNavigationLink {
                NetBirdNetworksView(viewModel: viewModel)
            } label: {
                linkLabel("Networks", systemImage: "network", value: "\(endpoint.networks.count(where: viewModel.isNetworkEnabled))/\(endpoint.networks.count)")
            }
        }
    }

    private func linkLabel(_ title: LocalizedStringKey, systemImage: String, value: String) -> some View {
        HStack {
            Label(title, systemImage: systemImage)
            Spacer()
            Text(value)
                .foregroundColor(.secondary)
                .lineLimit(1)
        }
    }

    private func peerLink(_ peer: NetBirdPeer) -> some View {
        FormNavigationLink {
            NetBirdPeerView(viewModel: viewModel, publicKey: peer.publicKey)
        } label: {
            HStack {
                NetBirdConnectionIndicator(peer: peer, size: 8)
                VStack(alignment: .leading, spacing: 4) {
                    Text(peer.displayName)
                    if let firstIP = peer.netBirdIPs.first {
                        Text(firstIP)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    let badges = peerBadges(peer)
                    if !badges.isEmpty {
                        PeerBadgesView(badges: badges)
                    }
                }
            }
        }
    }

    private func peerBadges(_ peer: NetBirdPeer) -> [PeerBadge] {
        var badges: [PeerBadge] = []
        if peer.exitNodeOption {
            badges.append(PeerBadge(id: "exit", text: "Exit Node", color: .blue))
        }
        if peer.expired {
            badges.append(PeerBadge(id: "expired", text: "Expired", color: .red))
        }
        return badges
    }
}

@MainActor
struct NetBirdConnectionIndicator: View {
    let peer: NetBirdPeer
    let size: CGFloat

    var body: some View {
        Image(systemName: peer.connectionSymbol)
            .font(.system(size: size))
            .foregroundStyle(peer.connectionColor)
            .accessibilityLabel(peer.connectionText)
    }
}
