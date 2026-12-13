import Foundation
import Libbox
import Library
import Perception
import SwiftUI

@MainActor
@Perceptible
public final class TailscalePingViewModel: BaseViewModel {
    public var isRunning = false
    public var latencyMs: Double = 0
    public var isDirect: Bool = false
    public var derpRegionCode: String = ""
    public var endpoint: String = ""
    public var peerRelay: String = ""
    public var hasResult = false
    public var pingError: String = ""
    public var latencyHistory: [CGFloat] = []

    private let maxHistorySize = 30
    @PerceptionIgnored private var pingSession: TailscalePingSession?

    public func start(endpointTag: String, peerIP: String) {
        latencyHistory = []
        hasResult = false
        pingError = ""
        isRunning = true

        let handler = PingHandler(self)

        Task { [weak self] in
            do {
                let session = try await Task.detached {
                    try CommandTarget.standaloneClient().startTailscalePing(endpointTag, peerIP, handler)
                }.value
                guard let self, self.isRunning else {
                    try? session?.close()
                    return
                }
                self.pingSession = session
            } catch {
                guard let self else { return }
                self.isRunning = false
            }
        }
    }

    deinit {
        try? pingSession?.close()
    }

    public func stop() {
        try? pingSession?.close()
        pingSession = nil
        isRunning = false
    }

    fileprivate func appendLatency(_ ms: Double) {
        latencyHistory.append(CGFloat(ms))
        if latencyHistory.count > maxHistorySize {
            latencyHistory.removeFirst()
        }
    }

    private final class PingHandler: TailscalePingHandler, @unchecked Sendable {
        private weak var viewModel: TailscalePingViewModel?

        init(_ viewModel: TailscalePingViewModel?) {
            self.viewModel = viewModel
        }

        func onPingResult(_ result: TailscalePingResult) {
            DispatchQueue.main.async { [self] in
                guard let viewModel, viewModel.isRunning else { return }
                if !result.error.isEmpty {
                    viewModel.pingError = result.error
                    return
                }
                viewModel.latencyMs = result.latencyMs
                viewModel.isDirect = result.isDirect
                viewModel.derpRegionCode = result.derpRegionCode
                viewModel.endpoint = result.endpoint
                viewModel.peerRelay = result.peerRelay
                viewModel.pingError = ""
                viewModel.hasResult = true
                viewModel.appendLatency(result.latencyMs)
            }
        }

        func onError(_: String) {
            DispatchQueue.main.async { [self] in
                guard let viewModel, viewModel.isRunning else { return }
                viewModel.isRunning = false
                viewModel.pingSession = nil
            }
        }
    }
}
