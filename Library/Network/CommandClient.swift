import Combine
import Foundation
import Libbox
import os
import Perception
#if canImport(UIKit)
    import UIKit
#endif

private let logger = Logger(category: "CommandClient")

public struct LogEntry: Identifiable {
    public let id = UUID()
    public let level: Int
    public let message: String

    public init(level: Int, message: String) {
        self.level = level
        self.message = message
    }
}

public struct LogBuffer {
    public var entries: [LogEntry]
    /// Cumulative count of entries trimmed from the front since the last reset,
    /// letting consumers compute incremental deltas after the buffer saturates.
    public var droppedCount: Int

    public init(entries: [LogEntry] = [], droppedCount: Int = 0) {
        self.entries = entries
        self.droppedCount = droppedCount
    }

    public var totalCount: Int {
        droppedCount + entries.count
    }
}

public enum LogLevel: Int, CaseIterable, Identifiable {
    public var id: Self {
        self
    }

    case error = 2
    case warn = 3
    case info = 4
    case debug = 5
    case trace = 6

    public var name: String {
        switch self {
        case .error:
            return "Error"
        case .warn:
            return "Warn"
        case .info:
            return "Info"
        case .debug:
            return "Debug"
        case .trace:
            return "Trace"
        }
    }
}

public struct TrafficSnapshot {
    public var status: LibboxStatusMessage?
    public var uplinkHistory: [CGFloat]
    public var downlinkHistory: [CGFloat]

    public init(
        status: LibboxStatusMessage? = nil,
        uplinkHistory: [CGFloat] = Array(repeating: 0, count: 30),
        downlinkHistory: [CGFloat] = Array(repeating: 0, count: 30)
    ) {
        self.status = status
        self.uplinkHistory = uplinkHistory
        self.downlinkHistory = downlinkHistory
    }
}

@Perceptible
public class CommandClient {
    public enum ConnectionType {
        case status
        case groups
        case log
        case clashMode
        case connections
        case outbounds
    }

    public enum Event {
        case connected
        case error(String)
    }

    private let connectionTypes: [ConnectionType]
    private let logMaxLines: Int
    private let localOnly: Bool
    @PerceptionIgnored private var commandClient: LibboxCommandClient?
    @PerceptionIgnored private var connectTask: Task<Void, Never>?
    @PerceptionIgnored private var activeConnectionToken: UInt64 = 0
    @PerceptionIgnored private var isConnecting = false
    @PerceptionIgnored private var suspended = false
    @PerceptionIgnored private var cancellables = Set<AnyCancellable>()
    public var isConnected: Bool
    public private(set) var isReconnecting = false
    public private(set) var startedAt: Date?
    public let events = PassthroughSubject<Event, Never>()
    // Coalesce traffic updates so SwiftUI re-renders once per status tick.
    private var trafficSnapshot = TrafficSnapshot()
    public var status: LibboxStatusMessage? {
        trafficSnapshot.status
    }

    public var groups: [OutboundGroup]?
    public var outbounds: [LibboxOutboundGroupItem]?
    public var logBuffer = LogBuffer()
    /// The server always sends the saved log backlog as the first message after
    /// subscribing (even when it is empty), so until it arrives an empty buffer
    /// means "still loading", not "no logs".
    public private(set) var initialLogsReceived = false
    public var defaultLogLevel = 0
    public var selectedLogLevel: Int?
    public var clashModeList: [String]
    public var clashMode: String

    public var connectionStateFilter = ConnectionStateFilter.active
    public var connectionSort = ConnectionSort.byDate
    public var connections: [LibboxConnection]?
    @PerceptionIgnored private lazy var connectionQueue = DispatchQueue(label: "CommandClient.connections", qos: .userInitiated)
    @PerceptionIgnored private var connectionsStore: LibboxConnections?

    public var uplinkHistory: [CGFloat] {
        trafficSnapshot.uplinkHistory
    }

    public var downlinkHistory: [CGFloat] {
        trafficSnapshot.downlinkHistory
    }

    // Batch processing for logs
    @PerceptionIgnored private var pendingLogs: [LogEntry] = []
    @PerceptionIgnored private var logBatchTimer: DispatchWorkItem?
    private let logBatchInterval: TimeInterval = 0.1 // 100ms batch window

    public init(_ connectionTypes: [ConnectionType], logMaxLines: Int = 3000, localOnly: Bool = false) {
        self.connectionTypes = connectionTypes
        self.logMaxLines = logMaxLines
        self.localOnly = localOnly
        clashModeList = []
        clashMode = ""
        isConnected = false
        #if canImport(UIKit)
            NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification)
                .sink { [weak self] _ in
                    self?.suspend()
                }
                .store(in: &cancellables)
            NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)
                .sink { [weak self] _ in
                    self?.resume()
                }
                .store(in: &cancellables)
        #endif
    }

    public convenience init(_ connectionType: ConnectionType, logMaxLines: Int = 300, localOnly: Bool = false) {
        self.init([connectionType], logMaxLines: logMaxLines, localOnly: localOnly)
    }

    public func setupMockData() {
        isConnected = true
        clashModeList = ["rule", "global", "direct"]
        clashMode = "rule"
        trafficSnapshot = TrafficSnapshot(
            uplinkHistory: Array(repeating: CGFloat(1000), count: 30),
            downlinkHistory: Array(repeating: CGFloat(5000), count: 30)
        )
    }

    public func connect() {
        if isConnected || isConnecting || suspended {
            return
        }
        startConnection()
    }

    private func startConnection() {
        if let commandClient {
            try? commandClient.disconnect()
            self.commandClient = nil
        }
        isConnecting = true
        connectionsStore = nil
        activeConnectionToken &+= 1
        let token = activeConnectionToken
        connectTask = Task { [weak self] in
            await self?.performConnection(token: token)
        }
    }

    public func disconnect() {
        suspended = false
        isReconnecting = false
        closeConnection()
        if isConnected {
            isConnected = false
        }
        startedAt = nil
    }

    private func closeConnection() {
        if let connectTask {
            connectTask.cancel()
            self.connectTask = nil
        }
        isConnecting = false
        activeConnectionToken &+= 1
        if let commandClient {
            try? commandClient.disconnect()
            self.commandClient = nil
        }
    }

    private func suspend() {
        guard !localOnly, CommandTarget.isRemote, isConnected || isConnecting else {
            return
        }
        closeConnection()
        suspended = true
    }

    private func resume() {
        guard suspended else {
            return
        }
        suspended = false
        isReconnecting = true
        startConnection()
    }

    public func loadStartedAt() {
        guard isConnected, startedAt == nil else { return }
        let token = activeConnectionToken
        Task.detached { [weak self] in
            guard let client = try? CommandTarget.standaloneClient() else { return }
            var value: Int64 = 0
            try? client.getStartedAt(&value)
            guard value > 0 else { return }
            let date = Date(timeIntervalSince1970: Double(value) / 1000)
            await MainActor.run {
                guard let self, self.activeConnectionToken == token, self.isConnected else { return }
                self.startedAt = date
            }
        }
    }

    private func flushPendingLogs() {
        logBatchTimer = nil
        guard !pendingLogs.isEmpty else { return }

        // Build the new buffer locally so subscribers see a single, consistent publish.
        var buffer = logBuffer
        buffer.entries.append(contentsOf: pendingLogs)
        pendingLogs.removeAll()
        if buffer.entries.count > logMaxLines {
            let removeCount = buffer.entries.count - logMaxLines
            buffer.entries.removeFirst(removeCount)
            buffer.droppedCount += removeCount
        }
        logBuffer = buffer
    }

    public func clearLogs() {
        logBatchTimer?.cancel()
        logBatchTimer = nil
        pendingLogs.removeAll()
        logBuffer = LogBuffer()
    }

    public func filterConnectionsNow() {
        guard let store = connectionsStore else { return }
        updateConnections(store, events: nil)
    }

    private func updateConnections(_ store: LibboxConnections, events: LibboxConnectionEvents?) {
        let token = activeConnectionToken
        let state = connectionStateFilter
        let sort = connectionSort
        connectionQueue.async {
            if let events {
                store.apply(events)
            } else {
                store.filterState(Int32(state.rawValue))
            }
            switch sort {
            case .byDate:
                store.sortByDate()
            case .byTraffic:
                store.sortByTraffic()
            case .byTrafficTotal:
                store.sortByTrafficTotal()
            }
            let iterator = store.iterator()!
            var snapshot: [LibboxConnection] = []
            while iterator.hasNext() {
                snapshot.append(iterator.next()!)
            }
            DispatchQueue.main.async { [weak self, snapshot] in
                guard let self, self.activeConnectionToken == token,
                      self.connectionStateFilter == state, self.connectionSort == sort else { return }
                self.connections = snapshot
            }
        }
    }

    private func initializeConnectionFilterState() async {
        let newFilter: ConnectionStateFilter = await .init(rawValue: SharedPreferences.connectionStateFilter.get()) ?? .active
        let newSort: ConnectionSort = await .init(rawValue: SharedPreferences.connectionSort.get()) ?? .byDate
        await MainActor.run {
            connectionStateFilter = newFilter
            connectionSort = newSort
        }
    }

    private nonisolated func performConnection(token: UInt64) async {
        if connectionTypes.contains(.connections) {
            await initializeConnectionFilterState()
        }

        let clientOptions = LibboxCommandClientOptions()
        for connectionType in connectionTypes {
            switch connectionType {
            case .status:
                clientOptions.addCommand(LibboxCommandStatus)
            case .groups:
                clientOptions.addCommand(LibboxCommandGroup)
            case .log:
                clientOptions.addCommand(LibboxCommandLog)
            case .clashMode:
                clientOptions.addCommand(LibboxCommandClashMode)
            case .connections:
                clientOptions.addCommand(LibboxCommandConnections)
            case .outbounds:
                clientOptions.addCommand(LibboxCommandOutbounds)
            }
        }
        clientOptions.statusInterval = Int64(NSEC_PER_SEC)
        let client: LibboxCommandClient
        if !localOnly, let server = CommandTarget.remoteServer {
            var clientError: NSError?
            let remoteClient = LibboxNewRemoteCommandClient(clientHandler(self, connectionToken: token), clientOptions, CommandTarget.libboxOptions(server), &clientError)
            if let clientError {
                await reportConnectError(token: token, error: clientError)
                await finishConnectionAttempt(token: token, client: nil)
                return
            }
            client = remoteClient!
        } else {
            client = LibboxNewCommandClient(clientHandler(self, connectionToken: token), clientOptions)!
        }
        do {
            try client.connect()
        } catch {
            await reportConnectError(token: token, error: error)
            await finishConnectionAttempt(token: token, client: nil)
            return
        }
        await finishConnectionAttempt(token: token, client: client)
    }

    private func reportConnectError(token: UInt64, error: Error) async {
        await MainActor.run { [self] in
            guard token == activeConnectionToken else { return }
            if isConnected {
                isConnected = false
            }
            isReconnecting = false
            startedAt = nil
            events.send(.error(error.localizedDescription))
        }
    }

    private func finishConnectionAttempt(token: UInt64, client: LibboxCommandClient?) async {
        await MainActor.run { [self] in
            guard token == activeConnectionToken else {
                if let client {
                    try? client.disconnect()
                }
                return
            }
            isConnecting = false
            connectTask = nil
            if let client {
                commandClient = client
            }
        }
    }

    private class clientHandler: NSObject, LibboxCommandClientHandlerProtocol {
        private let commandClient: CommandClient
        private let connectionToken: UInt64
        private var lastGroups: [OutboundGroup]?

        init(_ commandClient: CommandClient, connectionToken: UInt64) {
            self.commandClient = commandClient
            self.connectionToken = connectionToken
        }

        private func isActiveConnection() -> Bool {
            commandClient.activeConnectionToken == connectionToken
        }

        func connected() {
            DispatchQueue.main.async { [self] in
                guard isActiveConnection() else { return }
                if commandClient.connectionTypes.contains(.log) {
                    commandClient.initialLogsReceived = false
                    commandClient.clearLogs()
                }
                commandClient.isConnected = true
                commandClient.isReconnecting = false
                if commandClient.startedAt != nil {
                    commandClient.startedAt = nil
                    commandClient.loadStartedAt()
                }
                commandClient.events.send(.connected)
            }
        }

        func disconnected(_ message: String?) {
            DispatchQueue.main.async { [self] in
                guard isActiveConnection() else { return }
                commandClient.isConnected = false
                commandClient.isReconnecting = false
                commandClient.startedAt = nil
                if let message {
                    commandClient.events.send(.error(message))
                }
            }
            if let message {
                logger.debug("client disconnected: \(message)")
            }
        }

        func setDefaultLogLevel(_ level: Int32) {
            DispatchQueue.main.async { [self] in
                guard isActiveConnection() else { return }
                commandClient.defaultLogLevel = Int(level)
            }
        }

        func clearLogs() {
            DispatchQueue.main.async { [self] in
                guard isActiveConnection() else { return }
                commandClient.clearLogs()
            }
        }

        func writeLogs(_ messageList: (any LibboxLogIteratorProtocol)?) {
            guard let messageList, isActiveConnection() else { return }

            // Collect new logs
            var newLogs: [LogEntry] = []
            while messageList.hasNext() {
                let logEntry = messageList.next()!
                newLogs.append(LogEntry(level: Int(logEntry.level), message: logEntry.message))
            }

            DispatchQueue.main.async { [self] in
                guard isActiveConnection() else { return }
                if !commandClient.initialLogsReceived {
                    commandClient.initialLogsReceived = true
                }
                guard !newLogs.isEmpty else { return }
                commandClient.pendingLogs.append(contentsOf: newLogs)
                if commandClient.logBatchTimer == nil {
                    if commandClient.logBuffer.entries.isEmpty {
                        // First batch after connect: paint the backlog immediately
                        // instead of waiting out the batch window.
                        commandClient.flushPendingLogs()
                    } else {
                        let workItem = DispatchWorkItem { [weak commandClient] in
                            guard let commandClient else { return }
                            commandClient.flushPendingLogs()
                        }
                        commandClient.logBatchTimer = workItem
                        DispatchQueue.main.asyncAfter(deadline: .now() + commandClient.logBatchInterval, execute: workItem)
                    }
                }
            }
        }

        func writeStatus(_ message: LibboxStatusMessage?) {
            DispatchQueue.main.async { [self] in
                guard isActiveConnection() else { return }
                var snapshot = commandClient.trafficSnapshot
                snapshot.status = message
                if let message, message.trafficAvailable {
                    snapshot.uplinkHistory.removeFirst()
                    snapshot.uplinkHistory.append(CGFloat(message.uplink))

                    snapshot.downlinkHistory.removeFirst()
                    snapshot.downlinkHistory.append(CGFloat(message.downlink))
                }
                commandClient.trafficSnapshot = snapshot
            }
        }

        func writeGroups(_ groups: LibboxOutboundGroupIteratorProtocol?) {
            guard let groups, isActiveConnection() else { return }
            var newGroups: [OutboundGroup] = []
            while groups.hasNext() {
                newGroups.append(OutboundGroup(groups.next()!))
            }
            if newGroups == lastGroups {
                return
            }
            lastGroups = newGroups
            DispatchQueue.main.async { [self] in
                guard isActiveConnection() else { return }
                commandClient.groups = newGroups
            }
        }

        func writeOutbounds(_ message: (any LibboxOutboundGroupItemIteratorProtocol)?) {
            guard let message, isActiveConnection() else { return }
            var newOutbounds: [LibboxOutboundGroupItem] = []
            while message.hasNext() {
                newOutbounds.append(message.next()!)
            }
            DispatchQueue.main.async { [self] in
                guard isActiveConnection() else { return }
                commandClient.outbounds = newOutbounds
            }
        }

        func initializeClashMode(_ modeList: LibboxStringIteratorProtocol?, currentMode: String?) {
            DispatchQueue.main.async { [self] in
                guard isActiveConnection() else { return }
                commandClient.clashModeList = modeList!.toArray()
                commandClient.clashMode = currentMode!
            }
        }

        func updateClashMode(_ newMode: String?) {
            DispatchQueue.main.async { [self] in
                guard isActiveConnection() else { return }
                commandClient.clashMode = newMode!
            }
        }

        func write(_ events: LibboxConnectionEvents?) {
            guard let events else {
                return
            }
            DispatchQueue.main.async { [self] in
                guard isActiveConnection() else { return }
                let store: LibboxConnections
                if let existing = commandClient.connectionsStore {
                    store = existing
                } else {
                    store = LibboxNewConnections()!
                    store.filterState(Int32(commandClient.connectionStateFilter.rawValue))
                    commandClient.connectionsStore = store
                }
                commandClient.updateConnections(store, events: events)
            }
        }
    }
}

public enum ConnectionStateFilter: Int, CaseIterable, Identifiable {
    public var id: Self {
        self
    }

    case all
    case active
    case closed
}

public extension ConnectionStateFilter {
    var name: String {
        switch self {
        case .all:
            return NSLocalizedString("All", comment: "")
        case .active:
            return NSLocalizedString("Active", comment: "")
        case .closed:
            return NSLocalizedString("Closed", comment: "")
        }
    }
}

public enum ConnectionSort: Int, CaseIterable, Identifiable {
    public var id: Self {
        self
    }

    case byDate
    case byTraffic
    case byTrafficTotal
}

public extension ConnectionSort {
    var name: String {
        switch self {
        case .byDate:
            return NSLocalizedString("Date", comment: "")
        case .byTraffic:
            return NSLocalizedString("Traffic", comment: "")
        case .byTrafficTotal:
            return NSLocalizedString("Traffic Total", comment: "")
        }
    }
}
