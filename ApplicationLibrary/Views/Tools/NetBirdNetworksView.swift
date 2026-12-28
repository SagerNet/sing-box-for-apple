import Libbox
import Library
import Perception
import SwiftUI

@MainActor
struct NetBirdNetworksView: View {
    let viewModel: NetBirdStatusViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var alert: AlertState?

    var body: some View {
        WithPerceptionTracking {
            let networks = viewModel.endpoint?.networks ?? []
            FormView {
                ForEach(networks, id: \.id) { network in
                    WithPerceptionTracking {
                        networkToggle(network)
                    }
                }
            }
            .navigationTitle("Networks")
            .alert($alert)
            .onChangeCompat(of: networks.isEmpty) { shouldDismiss in
                if shouldDismiss {
                    dismiss()
                }
            }
        }
    }

    private func networkToggle(_ network: NetBirdNetwork) -> some View {
        let isEnabled = viewModel.isNetworkEnabled(network)
        return Toggle(isOn: Binding(
            get: { isEnabled },
            set: { enabled in
                Task {
                    do {
                        try await viewModel.setNetwork(network.id, enabled: enabled)
                    } catch {
                        alert = AlertState(action: enabled ? "enable network" : "disable network", error: error)
                    }
                }
            }
        )) {
            HStack {
                Image(systemName: "circle.fill")
                    .font(.system(size: 8))
                    .foregroundStyle(network.routes.contains { !$0.activePeer.isEmpty } ? .green : Color(.systemGray))
                VStack(alignment: .leading, spacing: 4) {
                    Text(network.id)
                    Text(network.routes.flatMap { $0.prefix.isEmpty ? $0.domains : [$0.prefix] }.joined(separator: ", "))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}
