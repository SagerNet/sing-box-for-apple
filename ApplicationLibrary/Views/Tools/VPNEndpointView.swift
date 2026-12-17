import Libbox
import Library
import Perception
import SwiftUI

@MainActor
struct VPNEndpointSections<Content: View>: View {
    let viewModel: VPNStatusViewModel
    let status: VPNEndpointStatus
    @Binding var alert: AlertState?
    @ViewBuilder let content: Content
    #if !os(tvOS)
        @StateModel private var browserProfile = VPNBrowserProfile()
    #endif

    var body: some View {
        let error = status.state == "error" ? status.error : ""
        Section("Status") {
            FormTextItem("State", "power") {
                HStack(spacing: 6) {
                    Image(systemName: "circle.fill")
                        .font(.system(size: 8))
                        .foregroundStyle(status.stateColor)
                    Text(status.stateText)
                }
            }
            if !status.lastError.isEmpty {
                FormTextItem("Last Error", status.lastError)
            }
            content
        }
        .task(id: error) {
            if !error.isEmpty {
                alert = AlertState(errorMessage: error)
            }
        }
        if status.hasAuthChallenge {
            VPNAuthChallengeView(viewModel: viewModel, challenge: status.authChallenge, alert: $alert)
                .id(status.authChallenge.target.challengeID)
                #if !os(tvOS)
                .environmentModel(browserProfile)
                #endif
        }
    }
}

@MainActor
struct VPNEndpointView: View {
    let viewModel: VPNStatusViewModel
    let endpointTag: String
    @Environment(\.dismiss) private var dismiss
    @State private var alert: AlertState?

    private var endpoint: VPNEndpointStatus? {
        viewModel.endpoint(tag: endpointTag)
    }

    var body: some View {
        WithPerceptionTracking {
            FormView {
                if let endpoint {
                    VPNEndpointSections(viewModel: viewModel, status: endpoint, alert: $alert) {
                        if endpoint.hasTunnelInfo {
                            tunnelInfoRows(endpoint.tunnelInfo)
                        }
                    }
                }
            }
            .navigationTitle(endpoint.map(viewModel.title(for:)) ?? "")
            .alert($alert)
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
}
