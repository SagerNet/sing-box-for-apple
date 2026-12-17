import Libbox
import Library
import Perception
import SwiftUI

extension VPNEndpointStatus {
    var stateColor: Color {
        switch state {
        case "connected": .green
        case "auth-pending": .orange
        case "connecting": .yellow
        case "error": .red
        default: Color(.systemGray)
        }
    }
}

@MainActor
@Perceptible
final class VPNStatusViewModel: BaseViewModel {
    private(set) var endpoints: [VPNEndpointStatus] = []
    @PerceptionIgnored private var subscription: VPNStatusSubscription?
    @PerceptionIgnored private var handler: StatusHandler?

    deinit {
        try? subscription?.close()
    }

    func endpoint(tag: String) -> VPNEndpointStatus? {
        endpoints.first { $0.endpointTag == tag }
    }

    func title(for endpoint: VPNEndpointStatus) -> String {
        if endpoints.contains(where: { $0.protocolName == endpoint.protocolName && $0.endpointTag != endpoint.endpointTag }) {
            return "\(endpoint.protocolName): \(endpoint.endpointTag)"
        }
        return endpoint.protocolName
    }

    func subscribe() {
        guard handler == nil else { return }
        let handler = StatusHandler(self)
        self.handler = handler
        Task { [weak self] in
            do {
                let subscription = try await Task.detached {
                    try CommandTarget.standaloneClient().subscribeVPNStatus(handler)
                }.value
                guard let self, self.handler === handler else {
                    try? subscription?.close()
                    return
                }
                self.subscription = subscription
            } catch {
                guard let self, self.handler === handler else { return }
                cancel()
                alert = AlertState(action: "subscribe VPN status", error: error)
            }
        }
    }

    func cancel() {
        handler = nil
        try? subscription?.close()
        subscription = nil
        endpoints = []
    }

    func submitForm(_ target: VPNAuthTarget, values: [String: String]) async throws {
        try await Task.detached {
            let fields = values.map { VPNFormValue(key: $0.key, value: $0.value) }
            try CommandTarget.standaloneClient().submitVPNFormResponse(target, fields)
        }.value
    }

    func submitBrowserResult(_ target: VPNAuthTarget, result: VPNBrowserResult) async throws {
        try await Task.detached {
            try CommandTarget.standaloneClient().submitVPNBrowserResponse(target, result)
        }.value
    }

    func requestDeviceCode(_ target: VPNAuthTarget) async throws {
        try await Task.detached {
            try CommandTarget.standaloneClient().requestVPNDeviceCode(target)
        }.value
    }

    private final class StatusHandler: VPNStatusHandler, @unchecked Sendable {
        private weak var viewModel: VPNStatusViewModel?

        init(_ viewModel: VPNStatusViewModel) {
            self.viewModel = viewModel
        }

        func onStatusUpdate(_ status: VPNStatusUpdate) {
            DispatchQueue.main.async { [self] in
                guard let viewModel, viewModel.handler === self else { return }
                viewModel.endpoints = status.endpoints
            }
        }

        func onError(_ message: String) {
            DispatchQueue.main.async { [self] in
                guard let viewModel, viewModel.handler === self else { return }
                viewModel.cancel()
                viewModel.alert = AlertState(errorMessage: message)
            }
        }
    }
}
