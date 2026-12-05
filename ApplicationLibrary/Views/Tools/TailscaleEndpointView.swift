import Library
import Perception
import SwiftUI

@MainActor
public struct TailscaleEndpointView: View {
    let viewModel: TailscaleStatusViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var showAuthURLQRCode = false
    @State private var alert: AlertState?
    #if !os(tvOS)
        @State private var sshPromptPeer: TailscalePeerData?
        @State private var sshPresentedSession: TailscaleSSHPresentedSession?
        @State private var pendingSSHSession: TailscaleSSHPresentedSession?
        @EnvironmentModel private var sendManager: TaildropSendManager
    #endif
    let endpointTag: String

    public init(viewModel: TailscaleStatusViewModel, endpointTag: String) {
        self.viewModel = viewModel
        self.endpointTag = endpointTag
    }

    private var endpoint: TailscaleEndpointData? {
        viewModel.endpoint(tag: endpointTag)
    }

    private var navigationTitleKey: LocalizedStringKey {
        viewModel.endpoints.count > 1 ? "Tailscale: \(endpointTag)" : "Tailscale"
    }

    public var body: some View {
        WithPerceptionTracking {
            FormView {
                if let endpoint {
                    Section("Status") {
                        FormTextItem("State", "power") {
                            HStack(spacing: 6) {
                                Image(systemName: "circle.fill")
                                    .font(.system(size: 8))
                                    .foregroundStyle(stateColor(endpoint.backendState))
                                Text(endpoint.stateText)
                            }
                        }
                        if endpoint.backendState == "Running", let selfPeer = endpoint.selfPeer {
                            FormNavigationLink {
                                TailscalePeerView(viewModel: viewModel, endpointTag: endpointTag, stableID: selfPeer.stableID)
                            } label: {
                                HStack {
                                    Label("This Device", systemImage: "laptopcomputer")
                                    Spacer()
                                    Text(selfPeer.displayName)
                                        .foregroundColor(.secondary)
                                        .lineLimit(1)
                                }
                            }
                        }
                        if endpoint.backendState == "Running", endpoint.hasExitNodeCandidates {
                            FormNavigationLink {
                                TailscaleExitNodePickerView(viewModel: viewModel, endpointTag: endpointTag)
                            } label: {
                                HStack {
                                    Label("Exit Node", systemImage: "arrow.triangle.turn.up.right.diamond")
                                    Spacer()
                                    Text(endpoint.exitNode?.displayName ?? String(localized: "Disabled"))
                                        .foregroundColor(.secondary)
                                        .lineLimit(1)
                                }
                            }
                        }
                        #if !os(tvOS)
                            if endpoint.backendState == "Running", endpoint.pendingFileCount > 0 || sendManager.hasSessions(endpointTag: endpointTag) {
                                FormNavigationLink {
                                    TaildropView(endpointTag: endpointTag)
                                } label: {
                                    HStack {
                                        Label("Taildrop", systemImage: "tray.and.arrow.down")
                                        Spacer()
                                        if sendManager.hasFailedSessions(endpointTag: endpointTag) {
                                            Image(systemName: "exclamationmark.circle.fill")
                                                .foregroundStyle(.red)
                                        } else if endpoint.waitingFileCount > 0 {
                                            Text(verbatim: "\(endpoint.waitingFileCount)")
                                                .foregroundColor(.secondary)
                                        } else if endpoint.receivingFileCount > 0 {
                                            Text("Receive")
                                                .foregroundColor(.secondary)
                                        } else if sendManager.isSending(endpointTag: endpointTag) {
                                            Text("Send")
                                                .foregroundColor(.secondary)
                                        }
                                    }
                                }
                            }
                        #endif
                        if !endpoint.authURL.isEmpty {
                            if let url = URL(string: endpoint.authURL) {
                                #if !os(tvOS)
                                    FormLink(destination: url) {
                                        Label("Open Auth URL", systemImage: "arrow.up.forward.app")
                                    }
                                #endif
                                FormButton {
                                    showAuthURLQRCode = true
                                } label: {
                                    Label("Open Auth URL as QR Code", systemImage: "qrcode")
                                }
                            }
                        }
                        if endpoint.backendState == "NeedsLogin", endpoint.authURL.isEmpty, !endpoint.keyAuth {
                            FormButton {
                                Task {
                                    do {
                                        try await viewModel.reauthenticate(endpointTag: endpointTag)
                                    } catch {
                                        alert = AlertState(action: "reauthenticate", error: error)
                                    }
                                }
                            } label: {
                                Label("Reauthenticate", systemImage: "key")
                            }
                        }
                    }

                    ForEach(endpoint.userGroups) { group in
                        Section {
                            ForEach(group.peers) { peer in
                                peerLink(peer)
                            }
                        } header: {
                            Text(group.displayName.isEmpty ? group.loginName : group.displayName)
                        }
                    }
                }
            }
            .navigationTitle(navigationTitleKey)
            .alert($alert)
            .sheet(isPresented: $showAuthURLQRCode) {
                WithPerceptionTracking {
                    if let endpoint {
                        URLQRCodeSheet(url: endpoint.authURL, title: String(localized: "Auth URL"))
                    }
                }
            }
            .onChangeCompat(of: endpoint == nil) { isNil in
                if isNil {
                    dismiss()
                }
            }
            #if !os(tvOS)
            .platformSheet(item: $sshPromptPeer, size: PlatformSheetSize(minWidth: 360, minHeight: 220), onDismiss: {
                if let session = pendingSSHSession {
                    pendingSSHSession = nil
                    sshPresentedSession = session
                }
            }) { peer in
                TailscaleSSHPromptView(peer: peer, endpointTag: endpointTag, onConnect: { session in pendingSSHSession = session })
            }
            .terminalPresentation(item: $sshPresentedSession)
            #endif
        }
    }

    private func peerLink(_ peer: TailscalePeerData) -> some View {
        FormNavigationLink {
            TailscalePeerView(viewModel: viewModel, endpointTag: endpointTag, stableID: peer.stableID)
        } label: {
            HStack {
                Image(systemName: "circle.fill")
                    .font(.system(size: 8))
                    .foregroundStyle(peer.online ? .green : Color(.systemGray))
                VStack(alignment: .leading, spacing: 4) {
                    Text(peer.displayName)
                    if let firstIP = peer.tailscaleIPs.first {
                        Text(firstIP)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    let badges = peerBadges(peer)
                    if !badges.isEmpty {
                        HStack(spacing: 4) {
                            ForEach(badges) { badge in
                                peerBadgeView(badge)
                            }
                        }
                    }
                }
            }
        }
        #if !os(tvOS)
        .contextMenu {
            if !peer.sshHostKeys.isEmpty, peer.online, !peer.tailscaleIPs.isEmpty {
                Button {
                    handleSSHFromPeerList(peer)
                } label: {
                    Label("Connect via SSH", systemImage: "terminal")
                }
            }
        }
        #endif
    }

    #if !os(tvOS)
        private func handleSSHFromPeerList(_ peer: TailscalePeerData) {
            Task {
                let quickPeers = await SharedPreferences.tailscaleSSHQuickConnectPeers.get()
                if quickPeers.contains(peer.stableID) {
                    let usernames = await SharedPreferences.tailscaleSSHRememberedUsernames.get()
                    let termTypes = await SharedPreferences.tailscaleSSHRememberedTerminalTypes.get()
                    #if os(macOS)
                        let forwardAgent = await SharedPreferences.tailscaleSSHForwardAgent.get()
                    #else
                        let forwardAgent = false
                    #endif
                    sshPresentedSession = TailscaleSSHPresentedSession(
                        endpointTag: endpointTag,
                        peerDisplayName: peer.displayName,
                        peerAddress: peer.tailscaleIPs.first!,
                        username: usernames[peer.stableID] ?? "root",
                        terminalType: termTypes[peer.stableID] ?? "xterm-256color",
                        hostKeys: peer.sshHostKeys,
                        forwardAgent: forwardAgent
                    )
                } else {
                    sshPromptPeer = peer
                }
            }
        }
    #endif

    private func peerBadges(_ peer: TailscalePeerData) -> [PeerBadge] {
        guard peer.online else { return [] }
        var badges: [PeerBadge] = []
        if peer.shareeNode {
            badges.append(PeerBadge(id: "sharee", text: "Shared in", color: .red))
        }
        if peer.exitNodeOption {
            badges.append(PeerBadge(id: "exit", text: "Exit Node", color: .blue))
        }
        if peer.expired {
            badges.append(PeerBadge(id: "expired", text: "Expired", color: .red))
        } else if peer.keyExpiry > 0 {
            let date = Date(timeIntervalSince1970: TimeInterval(peer.keyExpiry))
            let now = Date()
            let oneMonth: TimeInterval = 30 * 24 * 60 * 60
            if date.timeIntervalSince(now) <= oneMonth {
                let formatter = RelativeDateTimeFormatter()
                formatter.unitsStyle = .abbreviated
                let relative = formatter.localizedString(for: date, relativeTo: now)
                badges.append(PeerBadge(id: "expires", text: "Expires \(relative)", color: .gray))
            }
        } else {
            badges.append(PeerBadge(id: "expiry-disabled", text: "Key expiry disabled", color: .gray))
        }
        if !peer.sshHostKeys.isEmpty {
            badges.append(PeerBadge(id: "ssh", text: "SSH", color: .green))
        }
        return badges
    }

    private func peerBadgeView(_ badge: PeerBadge) -> some View {
        Text(badge.text)
            .font(.caption2)
            .foregroundStyle(.white)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(badge.color, in: Capsule())
    }

    private struct PeerBadge: Identifiable {
        let id: String
        let text: LocalizedStringKey
        let color: Color
    }

    private func stateColor(_ state: String) -> Color {
        switch state {
        case "Running": .green
        case "NeedsLogin", "NeedsMachineAuth": .orange
        case "Starting": .yellow
        default: Color(.systemGray)
        }
    }
}
