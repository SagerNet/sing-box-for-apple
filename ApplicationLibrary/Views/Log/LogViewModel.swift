import Foundation
import Libbox
import Library
import Perception
import SwiftUI
#if canImport(UIKit)
    import UIKit
#elseif canImport(AppKit)
    import AppKit
#endif

@MainActor
@Perceptible
public class LogDataModel {
    public var filteredLogs: [LogEntry] = []
    public private(set) var visibleLogs: [LogEntry] = []
    public private(set) var initialLogsReceived: Bool
    public private(set) var isConnected: Bool
    public var showFileExporter = false
    public var logFileURL: URL?

    private let commandClient: CommandClient
    @PerceptionIgnored private weak var viewModel: LogViewModel?
    private var debouncedSearchText: String
    @PerceptionIgnored private var pausedLogSnapshot: LogBuffer?
    @PerceptionIgnored private var lastPaused = false
    @PerceptionIgnored private var hasProcessed = false
    @PerceptionIgnored private var lastProcessedTotal = 0
    @PerceptionIgnored private var lastEffectiveLevel: Int?
    @PerceptionIgnored private var lastSearchText = ""
    @PerceptionIgnored private var isPreparingLogFile = false

    private static let maxVisibleLogs = 1000
    private static let maxFilteredLogs = 3000
    /// Trimming the head of visibleLogs makes the text view delete from the front of
    /// its storage, which invalidates layout for the whole document. Letting the
    /// window overgrow and trimming in chunks keeps steady-state batches append-only.
    private static let visibleLogsTrimThreshold = 1250

    private struct Inputs {
        let logBuffer: LogBuffer
        let effectiveLevel: Int
        let searchText: String
        let isPaused: Bool
        let initialLogsReceived: Bool
        let isConnected: Bool
    }

    private func rebuildVisibleLogs() {
        if filteredLogs.count <= Self.maxVisibleLogs {
            visibleLogs = filteredLogs
        } else {
            visibleLogs = Array(filteredLogs.suffix(Self.maxVisibleLogs))
        }
    }

    private func appendVisibleLogs(_ newLogs: [LogEntry]) {
        visibleLogs.append(contentsOf: newLogs)
        if visibleLogs.count > Self.visibleLogsTrimThreshold {
            visibleLogs.removeFirst(visibleLogs.count - Self.maxVisibleLogs)
        }
    }

    public init(commandClient: CommandClient, viewModel: LogViewModel) {
        self.commandClient = commandClient
        self.viewModel = viewModel
        debouncedSearchText = viewModel.searchText
        initialLogsReceived = commandClient.initialLogsReceived
        isConnected = commandClient.isConnected
    }

    public func observe() async {
        guard let viewModel else { return }
        async let debounce: Void = debounceSearchText(of: viewModel)
        for await inputs in Perceptions({ [self] in
            Inputs(
                logBuffer: commandClient.logBuffer,
                effectiveLevel: viewModel.selectedLogLevel ?? commandClient.defaultLogLevel,
                searchText: debouncedSearchText,
                isPaused: viewModel.isPaused,
                initialLogsReceived: commandClient.initialLogsReceived,
                isConnected: commandClient.isConnected
            )
        }) {
            apply(inputs)
        }
        await debounce
    }

    private func debounceSearchText(of viewModel: LogViewModel) async {
        var pending: Task<Void, Never>?
        for await searchText in Perceptions({ viewModel.searchText }) {
            pending?.cancel()
            pending = Task {
                try? await Task.sleep(nanoseconds: 300 * NSEC_PER_MSEC)
                guard !Task.isCancelled else { return }
                debouncedSearchText = searchText
            }
        }
        pending?.cancel()
    }

    private func apply(_ inputs: Inputs) {
        initialLogsReceived = inputs.initialLogsReceived
        isConnected = inputs.isConnected
        let effectiveLevel = inputs.effectiveLevel
        let searchText = inputs.searchText

        if inputs.isPaused, !lastPaused {
            pausedLogSnapshot = inputs.logBuffer
        } else if !inputs.isPaused, lastPaused {
            pausedLogSnapshot = nil
        }
        lastPaused = inputs.isPaused

        let sourceBuffer = pausedLogSnapshot ?? inputs.logBuffer
        let filter: (LogEntry) -> Bool = { log in
            log.level <= effectiveLevel &&
                (searchText.isEmpty || log.message.contains(searchText))
        }

        if hasProcessed, effectiveLevel == lastEffectiveLevel, searchText == lastSearchText {
            let newCount = sourceBuffer.totalCount - lastProcessedTotal
            if newCount == 0 {
                return
            }
            // Tracking the cumulative total keeps appends incremental even after
            // the buffer saturates and starts dropping entries from the front.
            if newCount > 0, newCount <= sourceBuffer.entries.count {
                lastProcessedTotal = sourceBuffer.totalCount
                let newFilteredLogs = sourceBuffer.entries.suffix(newCount).filter(filter)
                guard !newFilteredLogs.isEmpty else {
                    return
                }
                filteredLogs.append(contentsOf: newFilteredLogs)
                if filteredLogs.count > Self.maxFilteredLogs {
                    filteredLogs.removeFirst(filteredLogs.count - Self.maxFilteredLogs)
                }
                appendVisibleLogs(newFilteredLogs)
                return
            }
        }

        filteredLogs = sourceBuffer.entries.filter(filter)
        rebuildVisibleLogs()
        hasProcessed = true
        lastProcessedTotal = sourceBuffer.totalCount
        lastEffectiveLevel = effectiveLevel
        lastSearchText = searchText
    }

    public func clearLogs() {
        viewModel?.isPaused = false
        pausedLogSnapshot = nil
        lastPaused = false
        hasProcessed = false
        lastProcessedTotal = 0
        lastEffectiveLevel = nil
        lastSearchText = ""
        filteredLogs = []
        visibleLogs = []
        commandClient.clearLogs()
        Task.detached {
            try? CommandTarget.standaloneClient().clearLogs()
        }
    }

    public func getLogsText() -> String {
        filteredLogs.map(\.message).joined(separator: "\n")
    }

    #if !os(tvOS)
        private static let dateFormatter: DateFormatter = {
            let formatter = DateFormatter()
            formatter.dateFormat = "yyyy-MM-dd-HH:mm:ss"
            return formatter
        }()

        public func copyToClipboard() {
            let text = getLogsText()
            #if os(iOS)
                UIPasteboard.general.string = text
            #elseif os(macOS)
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text, forType: .string)
            #endif
        }

        public func cleanupLogFile(_ url: URL?) async {
            guard let url else { return }
            if logFileURL == url {
                logFileURL = nil
            }
            await BlockingIO.run {
                try? FileManager.default.removeItem(at: url)
            }
        }

        public func prepareLogFile(export: Bool = false) async {
            guard !isPreparingLogFile else { return }
            isPreparingLogFile = true
            defer { isPreparingLogFile = false }
            let text = getLogsText()
            await cleanupLogFile(logFileURL)
            let dateString = Self.dateFormatter.string(from: Date())
            let fileURL = FilePath.cacheDirectory.appendingPathComponent("logs-\(dateString)-\(UUID().uuidString).txt")
            do {
                try Task.checkCancellation()
                try await BlockingIO.run {
                    try text.write(to: fileURL, atomically: true, encoding: .utf8)
                }
                try Task.checkCancellation()
                showFileExporter = export
                logFileURL = fileURL
            } catch {
                await cleanupLogFile(fileURL)
                if !Task.isCancelled {
                    viewModel?.alert = AlertState(action: "prepare log file", error: error)
                }
            }
        }
    #endif
}

@MainActor
@Perceptible
public class LogViewModel: BaseViewModel {
    public var selectedLogLevel: Int?
    public var isPaused = false
    public var searchText = ""
    public var isSearching = false

    public let commandClient: CommandClient
    @PerceptionIgnored public private(set) var dataModel: LogDataModel!

    public init(commandClient: CommandClient, searchText: String = "") {
        self.commandClient = commandClient
        super.init()
        self.searchText = searchText
        isSearching = !searchText.isEmpty
        dataModel = LogDataModel(commandClient: commandClient, viewModel: self)
    }

    public func togglePause() {
        isPaused.toggle()
    }

    public func toggleSearch() {
        isSearching.toggle()
        if !isSearching {
            searchText = ""
        }
    }
}
