import Libbox
import Library
import Perception
import SwiftUI

@MainActor
struct VPNEndpointView: View {
    let viewModel: VPNStatusViewModel
    let endpointTag: String
    @Environment(\.dismiss) private var dismiss
    @State private var alert: AlertState?
    @State private var showAuthURLQRCode = false
    @State private var browserSession: VPNBrowserSession?

    private var endpoint: VPNEndpointStatus? {
        viewModel.endpoints.first { $0.endpointTag == endpointTag }
    }

    private var error: String {
        guard let endpoint, !endpoint.hasAuthChallenge else { return "" }
        return endpoint.error.isEmpty ? endpoint.lastError : endpoint.error
    }

    var body: some View {
        WithPerceptionTracking {
            FormView {
                if let endpoint {
                    Section("Status") {
                        FormTextItem("State", "power") {
                            HStack(spacing: 6) {
                                Image(systemName: "circle.fill")
                                    .font(.system(size: 8))
                                    .foregroundStyle(stateColor(endpoint.state))
                                Text(endpoint.stateText)
                            }
                        }
                        if endpoint.hasTunnelInfo {
                            tunnelInfoRows(endpoint.tunnelInfo)
                        }
                    }
                    if endpoint.hasAuthChallenge {
                        VPNAuthChallengeView(
                            viewModel: viewModel,
                            challenge: endpoint.authChallenge,
                            alert: $alert,
                            showAuthURLQRCode: $showAuthURLQRCode,
                            browserSession: $browserSession
                        )
                        .id(endpoint.authChallenge.target.challengeID)
                    }
                }
            }
            .navigationTitle(endpoint.map(viewModel.title(for:)) ?? "")
            .alert($alert)
            .sheet(isPresented: $showAuthURLQRCode) {
                WithPerceptionTracking {
                    if let endpoint {
                        URLQRCodeSheet(url: endpoint.authChallenge.openURL, title: String(localized: "Auth URL"))
                    }
                }
            }
            #if !os(tvOS)
            .platformSheet(item: $browserSession) { session in
                VPNBrowserView(request: session.request, onResult: session.onResult)
            }
            #endif
            .task(id: error) { [error] in
                if !error.isEmpty {
                    alert = AlertState(errorMessage: error)
                }
            }
            .onChangeCompat(of: endpoint?.authChallenge.target.challengeID) {
                showAuthURLQRCode = false
                browserSession = nil
            }
            .onChangeCompat(of: endpoint == nil) { isNil in
                if isNil {
                    dismiss()
                }
            }
        }
    }

    @ViewBuilder
    private func tunnelInfoRows(_ info: VPNTunnelInfo) -> some View {
        if !info.server.isEmpty {
            FormTextItem("Server", info.server)
        }
        if !info.flavor.isEmpty {
            FormTextItem("Flavor", info.flavor)
        }
        if !info.transport.isEmpty {
            FormTextItem("Transport", info.transport)
        }
        if !info.network.isEmpty {
            FormTextItem("Network", info.network)
        }
        if !info.cipher.isEmpty {
            FormTextItem("Cipher", info.cipher)
        }
        if !info.authMethod.isEmpty {
            FormTextItem("Authentication", info.authMethod)
        }
        if !info.localAddress.isEmpty {
            FormTextItem("Local", info.localAddress)
        }
        if !info.remoteAddress.isEmpty {
            FormTextItem("Remote", info.remoteAddress)
        }
        if !info.iPv4.isEmpty {
            FormTextItem("IPv4", info.iPv4.joined(separator: ", "))
        }
        if !info.iPv6.isEmpty {
            FormTextItem("IPv6", info.iPv6.joined(separator: ", "))
        }
        if !info.dns.isEmpty {
            FormTextItem("DNS", info.dns.joined(separator: ", "))
        }
        if info.mtu > 0 {
            FormTextItem("MTU", String(info.mtu))
        }
        if info.connectedSince > 0 {
            FormTextItem("Connected", relativeTime(info.connectedSince))
        }
    }

    private func relativeTime(_ timestamp: Int64) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .abbreviated
        return formatter.localizedString(for: Date(timeIntervalSince1970: TimeInterval(timestamp)), relativeTo: Date())
    }

    private func stateColor(_ state: String) -> Color {
        switch state {
        case "connected": .green
        case "auth-pending": .orange
        case "connecting": .yellow
        case "error": .red
        default: Color(.systemGray)
        }
    }
}
