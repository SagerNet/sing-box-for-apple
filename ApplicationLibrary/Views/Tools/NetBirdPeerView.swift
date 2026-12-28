import Libbox
import Library
import Perception
import SwiftUI

@MainActor
struct NetBirdPeerView: View {
    let viewModel: NetBirdStatusViewModel
    let publicKey: String

    @Environment(\.dismiss) private var dismiss
    @State private var alert: AlertState?
    @StateModel private var pingViewModel = NetBirdPingViewModel()

    private var isSelf: Bool {
        viewModel.endpoint?.selfPeer?.publicKey == publicKey
    }

    private var peer: NetBirdPeer? {
        isSelf ? viewModel.endpoint?.selfPeer : viewModel.peers.first { $0.publicKey == publicKey }
    }

    var body: some View {
        WithPerceptionTracking {
            FormView {
                if let peer {
                    if isSelf {
                        Section("Network") {
                            FormButton(role: .destructive) {
                                Task {
                                    do {
                                        try await viewModel.logout()
                                    } catch {
                                        alert = AlertState(action: "logout", error: error)
                                    }
                                }
                            } label: {
                                Label("Log out", systemImage: "rectangle.portrait.and.arrow.right").foregroundColor(.red)
                            }
                        }
                    }
                    Section("NetBird Addresses") {
                        if !peer.fqdn.isEmpty {
                            PeerAddressRow(formatFQDN(peer.fqdn), label: "FQDN")
                        }
                        ForEach(peer.netBirdIPs, id: \.self) { ip in
                            PeerAddressRow(ip, label: ip.contains(":") ? "IPv6" : "IPv4")
                        }
                    }
                    if !isSelf {
                        connectionSection(peer)
                        if peer.expired || peer.exitNodeOption {
                            detailsSection(peer)
                        }
                    }
                }
            }
            .navigationTitle(peer?.displayName ?? "")
            .alert($alert)
            .onChangeCompat(of: pingViewModel.streamError) { error in
                if let error {
                    alert = AlertState(errorMessage: error)
                }
            }
            .onChangeCompat(of: peer?.expired == true) { expired in
                if expired {
                    pingViewModel.stop()
                }
            }
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #elseif os(macOS)
            .navigationSubtitle(isSelf ? "" : peer?.connectionText ?? "")
            #endif
            .toolbar {
                #if !os(macOS)
                    ToolbarItem(placement: .principal) {
                        if let peer {
                            VStack(spacing: 4) {
                                Text(peer.displayName)
                                    .font(.headline)
                                if !isSelf {
                                    HStack(spacing: 4) {
                                        NetBirdConnectionIndicator(peer: peer, size: 6)
                                        Text(peer.connectionText)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                    }
                #endif
            }
            .onDisappear {
                pingViewModel.stop()
            }
            .onChangeCompat(of: peer == nil) { isNil in
                if isNil {
                    dismiss()
                }
            }
        }
    }

    private func connectionSection(_ peer: NetBirdPeer) -> some View {
        let samples = pingViewModel.samples
        let replies = samples.filter(\.error.isEmpty)
        return Section {
            HStack(spacing: 8) {
                if peer.connection == "connected" {
                    Image(systemName: peer.relayed ? "arrow.triangle.2.circlepath" : "arrow.right")
                        .foregroundStyle(peer.connectionColor)
                } else {
                    NetBirdConnectionIndicator(peer: peer, size: 8)
                }
                Text(peer.connectionText)
                    .foregroundStyle(peer.connectionColor)
                Spacer()
                if let sample = samples.last, sample.error.isEmpty {
                    Text(verbatim: "\(Int(sample.latencyMs)) ms")
                        .font(.headline)
                } else if samples.isEmpty, pingViewModel.isRunning {
                    FormProgressView()
                }
            }
            if peer.connection == "connected" {
                if peer.relayed, !peer.relayServer.isEmpty {
                    FormTextItem("Relay server", peer.relayServer)
                }
                if !peer.endpoint.isEmpty {
                    FormTextItem("Endpoint", peer.endpoint)
                }
            }
            if let lastReply = replies.last {
                PingChartView(latencyHistory: replies.map { CGFloat($0.latencyMs) }, isDirect: lastReply.isDirect)
            }
            if let sample = samples.last, !sample.error.isEmpty {
                Text(sample.error)
                    .foregroundStyle(.secondary)
            }
        } header: {
            HStack {
                Text("Connection")
                Spacer()
                if !peer.expired {
                    Text("Ping")
                    ActionIconButton(pingViewModel.isRunning ? "stop.fill" : "play.fill") {
                        if pingViewModel.isRunning {
                            pingViewModel.stop()
                        } else {
                            Task {
                                do {
                                    try await pingViewModel.start(endpointTag: viewModel.endpointTag, publicKey: publicKey)
                                } catch {
                                    alert = AlertState(action: "start NetBird ping", error: error)
                                }
                            }
                        }
                    }
                    .textCase(nil)
                }
            }
        }
    }

    private func detailsSection(_ peer: NetBirdPeer) -> some View {
        Section("Details") {
            if peer.expired {
                FormTextItem("Key Expiry", "key") {
                    Text("Expired")
                        .foregroundStyle(.red)
                }
            }
            if peer.exitNodeOption {
                FormTextItem("Exit Node", "arrow.triangle.turn.up.right.diamond") {
                    Text(peer.exitNode ? "Active" : "Available")
                }
            }
        }
    }
}
