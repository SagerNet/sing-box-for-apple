import Foundation
import Libbox
import Library
import Perception
import SwiftUI

@MainActor
@Perceptible
public final class STUNTestViewModel: BaseViewModel, OutboundSelectable {
    public var phase: Int32 = -1
    public var externalAddr: String = ""
    public var latencyMs: Int32 = 0
    public var natMapping: Int32 = 0
    public var natFiltering: Int32 = 0
    public var natTypeSupported: Bool = false
    public var isRunning = false
    public var selectedOutbound: String = ""
    public private(set) var isLoadingPreferences = true

    public var server: String = STUNDefaultServer {
        didSet {
            guard !isLoadingPreferences else { return }
            saveServerTask?.cancel()
            saveServerTask = Task {
                try? await Task.sleep(nanoseconds: 300_000_000)
                guard !Task.isCancelled else { return }
                await SharedPreferences.stunServer.set(server)
            }
        }
    }

    @PerceptionIgnored private var saveServerTask: Task<Void, Never>?
    @PerceptionIgnored private var standaloneTest: STUNTest?
    @PerceptionIgnored private var stunSession: STUNTestSession?
    @PerceptionIgnored private var runningTask: Task<Void, Never>?

    public func loadPreferences() async {
        let saved = await SharedPreferences.stunServer.get()
        guard !Task.isCancelled else { return }
        if !saved.isEmpty {
            server = saved
        }
        isLoadingPreferences = false
    }

    public func startTest(vpnConnected: Bool) {
        phase = -1
        externalAddr = ""
        latencyMs = 0
        natMapping = 0
        natFiltering = 0
        natTypeSupported = false
        isRunning = true

        let server = server
        let outboundTag = selectedOutbound

        if vpnConnected {
            let handler = TestHandler(self)
            Task { [weak self] in
                do {
                    let session = try await Task.detached {
                        try CommandTarget.standaloneClient().startSTUNTest(server, outboundTag, handler)
                    }.value
                    guard let self, self.isRunning else {
                        try? session?.close()
                        return
                    }
                    self.stunSession = session
                } catch {
                    guard let self else { return }
                    self.isRunning = false
                    self.alert = AlertState(action: "STUN test", error: error)
                }
            }
        } else {
            let test = newSTUNTest()!
            standaloneTest = test
            let handler = TestHandler(self)
            test.start(server, handler)
        }
    }

    deinit {
        try? stunSession?.close()
        runningTask?.cancel()
        standaloneTest?.cancel()
    }

    public func cancel() {
        try? stunSession?.close()
        stunSession = nil
        runningTask?.cancel()
        runningTask = nil
        standaloneTest?.cancel()
        standaloneTest = nil
        isRunning = false
    }

    private final class TestHandler: STUNTestHandler, @unchecked Sendable {
        private weak var viewModel: STUNTestViewModel?

        init(_ viewModel: STUNTestViewModel?) {
            self.viewModel = viewModel
        }

        func onProgress(_ progress: STUNTestProgress) {
            DispatchQueue.main.async { [self] in
                guard let viewModel, viewModel.isRunning else { return }
                viewModel.phase = progress.phase
                if !progress.externalAddr.isEmpty {
                    viewModel.externalAddr = progress.externalAddr
                }
                if progress.latencyMs > 0 {
                    viewModel.latencyMs = progress.latencyMs
                }
                viewModel.natMapping = progress.natMapping
                viewModel.natFiltering = progress.natFiltering
            }
        }

        func onResult(_ result: STUNTestResult) {
            DispatchQueue.main.async { [self] in
                guard let viewModel, viewModel.isRunning else { return }
                viewModel.phase = STUNPhaseDone
                viewModel.externalAddr = result.externalAddr
                viewModel.latencyMs = result.latencyMs
                viewModel.natMapping = result.natMapping
                viewModel.natFiltering = result.natFiltering
                viewModel.natTypeSupported = result.natTypeSupported
                viewModel.isRunning = false
                viewModel.stunSession = nil
                viewModel.runningTask = nil
                viewModel.standaloneTest = nil
            }
        }

        func onError(_ message: String) {
            DispatchQueue.main.async { [self] in
                guard let viewModel, viewModel.isRunning else { return }
                viewModel.isRunning = false
                viewModel.stunSession = nil
                viewModel.runningTask = nil
                viewModel.standaloneTest = nil
                if !message.isEmpty {
                    viewModel.alert = AlertState(errorMessage: message)
                }
            }
        }
    }
}
