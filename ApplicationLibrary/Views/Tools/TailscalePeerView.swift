import Libbox
import Library
import Perception
import SwiftUI

@MainActor
public struct TailscalePeerView: View {
    let viewModel: TailscaleStatusViewModel
    let endpointTag: String
    let stableID: String

    @Environment(\.dismiss) private var dismiss
    @State private var alert: AlertState?
    @StateModel private var pingViewModel = TailscalePingViewModel()
    #if !os(tvOS)
        @State private var sshPromptPresented = false
        @State private var sshPresentedSession: TailscaleSSHPresentedSession?
        @State private var pendingSSHSession: TailscaleSSHPresentedSession?
    #endif

    public init(viewModel: TailscaleStatusViewModel, endpointTag: String, stableID: String) {
        self.viewModel = viewModel
        self.endpointTag = endpointTag
        self.stableID = stableID
    }

    private var endpoint: TailscaleEndpointData? {
        viewModel.endpoint(tag: endpointTag)
    }

    private var isSelf: Bool {
        endpoint?.selfPeer?.stableID == stableID
    }

    private var peer: TailscalePeerData? {
        guard let endpoint, endpoint.isRunning else { return nil }
        if isSelf {
            return endpoint.selfPeer
        }
        return endpoint.userGroups.lazy.flatMap(\.peers).first { $0.stableID == stableID }
    }

    public var body: some View {
        WithPerceptionTracking {
            FormView {
                if let endpoint, let peer {
                    if isSelf, !endpoint.networkName.isEmpty || !endpoint.keyAuth {
                        Section("Network") {
                            if !endpoint.networkName.isEmpty {
                                PeerAddressRow(endpoint.networkName, label: "Network")
                            }
                            if !endpoint.keyAuth {
                                FormButton {
                                    Task {
                                        do {
                                            try await viewModel.reauthenticate(endpointTag: endpointTag)
                                            dismiss()
                                        } catch {
                                            alert = AlertState(action: "reauthenticate", error: error)
                                        }
                                    }
                                } label: {
                                    Label("Reauthenticate", systemImage: "key")
                                }
                                FormButton(role: .destructive) {
                                    Task {
                                        await viewModel.logout(endpointTag: endpointTag)
                                    }
                                } label: {
                                    Label("Log out", systemImage: "rectangle.portrait.and.arrow.right").foregroundColor(.red)
                                }
                            }
                        }
                    }
                    Section("Tailscale Addresses") {
                        if !peer.dnsName.isEmpty {
                            PeerAddressRow(formatFQDN(peer.dnsName), label: "MagicDNS")
                        }
                        if !peer.hostName.isEmpty {
                            PeerAddressRow(peer.hostName, label: String(localized: "Hostname"))
                        }
                        ForEach(Array(peer.tailscaleIPs.enumerated()), id: \.offset) { _, ip in
                            if ip.contains(":") {
                                PeerAddressRow(ip, label: "IPv6")
                            } else {
                                PeerAddressRow(ip, label: "IPv4")
                            }
                        }
                    }

                    if !isSelf, peer.online, let peerIP = peer.tailscaleIPs.first {
                        Section {
                            if pingViewModel.hasResult {
                                connectionTypeRow
                                if pingViewModel.isDirect, !pingViewModel.endpoint.isEmpty {
                                    FormTextItem("Endpoint", pingViewModel.endpoint)
                                }
                                if !pingViewModel.isDirect, !pingViewModel.peerRelay.isEmpty {
                                    FormTextItem("Peer relay", pingViewModel.peerRelay)
                                }
                                if !pingViewModel.isDirect, pingViewModel.peerRelay.isEmpty, !pingViewModel.derpRegionCode.isEmpty {
                                    FormTextItem("DERP region", pingViewModel.derpRegionCode)
                                }
                            }
                            if pingViewModel.isRunning, pingViewModel.hasResult {
                                PingChartView(latencyHistory: pingViewModel.latencyHistory, isDirect: pingViewModel.isDirect)
                            }
                            if !pingViewModel.pingError.isEmpty {
                                Text(pingViewModel.pingError)
                                    .foregroundStyle(.red)
                            } else if pingViewModel.isRunning, !pingViewModel.hasResult {
                                HStack(spacing: 8) {
                                    ProgressView()
                                        .controlSize(.small)
                                    Text("Connecting...")
                                        .foregroundStyle(.secondary)
                                }
                            } else if !pingViewModel.hasResult {
                                Text("No data")
                                    .foregroundStyle(.secondary)
                            }
                        } header: {
                            HStack {
                                Text("Ping")
                                Spacer()
                                ActionIconButton(pingViewModel.isRunning ? "stop.fill" : "play.fill") {
                                    if pingViewModel.isRunning {
                                        pingViewModel.stop()
                                    } else {
                                        pingViewModel.start(endpointTag: endpointTag, peerIP: peerIP)
                                    }
                                }
                                .textCase(nil)
                            }
                        }
                    }

                    #if !os(tvOS)
                        if !isSelf, peer.online, peer.canReceiveFiles, endpoint.canShareFiles {
                            Section("Taildrop") {
                                TaildropSendZone(endpointTag: endpointTag, peerStableID: peer.stableID, peerName: peer.displayName)
                                    .listRowInsets(EdgeInsets())
                            }
                        }
                    #endif

                    Section("Details") {
                        if peer.expired {
                            FormTextItem("Key Expiry", "key") {
                                Text("Expired")
                                    .foregroundStyle(.red)
                            }
                        } else if peer.keyExpiry > 0 {
                            FormTextItem("Key Expiry", "key") {
                                Text(relativeText(peer.keyExpiry))
                            }
                        } else {
                            FormTextItem("Key Expiry", "key") {
                                Text("Disabled")
                                    .foregroundStyle(.secondary)
                            }
                        }
                        if !peer.os.isEmpty {
                            FormTextItem("OS", "desktopcomputer") {
                                Text(peer.os)
                            }
                        }
                        if !peer.online, peer.lastSeen > 0 {
                            FormTextItem("Last Seen", "clock") {
                                Text(relativeText(peer.lastSeen))
                            }
                        }
                        if peer.exitNode {
                            FormTextItem("Exit Node", "arrow.triangle.turn.up.right.diamond") {
                                Text("Active")
                            }
                        } else if peer.exitNodeOption {
                            FormTextItem("Exit Node", "arrow.triangle.turn.up.right.diamond") {
                                Text("Available")
                            }
                        }
                        if peer.shareeNode {
                            FormTextItem("Shared in", "person.crop.circle.badge.exclamationmark") {
                                Text("Yes")
                            }
                        }
                        if !peer.sshHostKeys.isEmpty {
                            #if !os(tvOS)
                                if !isSelf, endpoint.canSSH(peer) {
                                    FormButton {
                                        sshPromptPresented = true
                                    } label: {
                                        HStack {
                                            Label("Connect via SSH", systemImage: "terminal")
                                            Spacer()
                                            Image(systemName: "chevron.right")
                                                .font(.caption.weight(.semibold))
                                                .foregroundStyle(.tertiary)
                                        }
                                    }
                                } else {
                                    FormTextItem("SSH", "terminal") {
                                        Text("Available")
                                    }
                                }
                            #else
                                FormTextItem("SSH", "terminal") {
                                    Text("Available")
                                }
                            #endif
                        }
                    }
                }
            }
            .navigationTitle(peer?.displayName ?? "")
            .alert($alert)
            #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
            #elseif os(macOS)
                .navigationSubtitle(isSelf ? "" : (peer?.online == true ? String(localized: "Connected") : String(localized: "Not Connected")))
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
                                            Image(systemName: "circle.fill")
                                                .font(.system(size: 6))
                                                .foregroundStyle(peer.online ? .green : Color(.systemGray))
                                            Text(peer.online ? "Connected" : "Not Connected")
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
                    if pingViewModel.isRunning {
                        pingViewModel.stop()
                    }
                }
                .onChangeCompat(of: peer == nil) { isNil in
                    if isNil {
                        #if !os(tvOS)
                            pendingSSHSession = nil
                            sshPromptPresented = false
                        #endif
                        dismiss()
                    }
                }
            #if !os(tvOS)
                .platformSheet(isPresented: $sshPromptPresented, size: PlatformSheetSize(minWidth: 360, minHeight: 220), onDismiss: {
                    if let session = pendingSSHSession {
                        pendingSSHSession = nil
                        sshPresentedSession = session
                    }
                }) {
                    WithPerceptionTracking {
                        if let peer {
                            TailscaleSSHPromptView(
                                peer: peer,
                                endpointTag: endpointTag,
                                onConnect: { session in pendingSSHSession = session }
                            )
                        }
                    }
                }
                .terminalPresentation(item: $sshPresentedSession)
            #endif
        }
    }

    private var connectionTypeRow: some View {
        HStack(spacing: 8) {
            if pingViewModel.isDirect {
                Image(systemName: "arrow.right")
                    .foregroundStyle(.green)
                Text("Direct connection")
                    .foregroundStyle(.green)
            } else if !pingViewModel.peerRelay.isEmpty {
                Image(systemName: "arrow.triangle.2.circlepath")
                    .foregroundStyle(.blue)
                Text("Peer relay connection")
                    .foregroundStyle(.blue)
            } else {
                Image(systemName: "arrow.triangle.2.circlepath")
                    .foregroundStyle(.orange)
                Text("DERP-relayed connection")
                    .foregroundStyle(.orange)
            }
            Spacer()
            Text(verbatim: "\(Int(pingViewModel.latencyMs)) ms")
                .font(.headline)
        }
    }

    private func relativeText(_ timestamp: Int64) -> String {
        let date = Date(timeIntervalSince1970: TimeInterval(timestamp))
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .full
        return formatter.localizedString(for: date, relativeTo: Date())
    }
}
