import Foundation
import Libbox
import Library
import Perception

@MainActor
@Perceptible
final class NetBirdPingViewModel {
    private(set) var samples: [NetBirdPingResult] = []
    private(set) var streamError: String?

    private let maxHistorySize = 30
    @PerceptionIgnored private var pingSession: NetBirdPingSession?
    private var handler: PingHandler?

    var isRunning: Bool {
        handler != nil
    }

    deinit {
        try? pingSession?.close()
    }

    func start(endpointTag: String, publicKey: String) async throws {
        streamError = nil
        let handler = PingHandler(self)
        self.handler = handler
        do {
            let session = try await Task.detached {
                try CommandTarget.standaloneClient().startNetBirdPing(endpointTag, publicKey, handler)
            }.value
            guard self.handler === handler else {
                try? session?.close()
                return
            }
            pingSession = session
        } catch {
            guard self.handler === handler else { return }
            stop()
            throw error
        }
    }

    func stop() {
        handler = nil
        try? pingSession?.close()
        pingSession = nil
        samples.removeAll()
    }

    private final class PingHandler: NetBirdPingHandler, @unchecked Sendable {
        private weak var viewModel: NetBirdPingViewModel?

        init(_ viewModel: NetBirdPingViewModel) {
            self.viewModel = viewModel
        }

        func onPingResult(_ result: NetBirdPingResult) {
            DispatchQueue.main.async { [self] in
                guard let viewModel, viewModel.handler === self else { return }
                viewModel.samples.append(result)
                if viewModel.samples.count > viewModel.maxHistorySize {
                    viewModel.samples.removeFirst()
                }
            }
        }

        func onError(_ message: String) {
            DispatchQueue.main.async { [self] in
                guard let viewModel, viewModel.handler === self else { return }
                viewModel.stop()
                viewModel.streamError = message
            }
        }
    }
}
