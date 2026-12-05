import Libbox
import Library
import Perception
import SwiftUI

@MainActor
@Perceptible
public class ConnectionDataModel {
    public private(set) var connections: [Connection] = []
    public private(set) var filteredConnections: [Connection] = []
    public private(set) var isLoading = true

    private let commandClient: CommandClient
    @PerceptionIgnored var searchText = "" {
        didSet {
            updateFilteredConnections()
        }
    }

    init(commandClient: CommandClient) {
        self.commandClient = commandClient
    }

    func observe() async {
        for await connections in Perceptions({ [commandClient] in
            commandClient.connections.map { ConnectionDataModel.convertConnections($0) }
        }) {
            if let connections {
                setConnections(connections)
            }
        }
    }

    func finishLoading() {
        if isLoading {
            isLoading = false
        }
    }

    private func setConnections(_ connections: [Connection]) {
        self.connections = connections
        updateFilteredConnections()
        finishLoading()
    }

    private func updateFilteredConnections() {
        if searchText.isEmpty {
            filteredConnections = connections
        } else {
            filteredConnections = connections.filter { $0.performSearch(searchText) }
        }
    }

    private static func convertConnections(_ goConnections: [LibboxConnection]) -> [Connection] {
        var connections = [Connection]()
        for goConnection in goConnections {
            if goConnection.outboundType == "dns" {
                continue
            }
            var closedAt: Date?
            if goConnection.closedAt > 0 {
                closedAt = Date(timeIntervalSince1970: Double(goConnection.closedAt) / 1000)
            }
            connections.append(Connection(
                id: goConnection.id_,
                inbound: goConnection.inbound,
                inboundType: goConnection.inboundType,
                ipVersion: goConnection.ipVersion,
                network: goConnection.network,
                source: goConnection.source,
                destination: goConnection.destination,
                domain: goConnection.domain,
                displayDestination: goConnection.displayDestination(),
                protocolName: goConnection.protocol,
                user: goConnection.user,
                fromOutbound: goConnection.fromOutbound,
                createdAt: Date(timeIntervalSince1970: Double(goConnection.createdAt) / 1000),
                closedAt: closedAt,
                upload: goConnection.uplink,
                download: goConnection.downlink,
                uploadTotal: goConnection.uplinkTotal,
                downloadTotal: goConnection.downlinkTotal,
                rule: goConnection.rule,
                outbound: goConnection.outbound,
                outboundType: goConnection.outboundType,
                chain: goConnection.chain()!.toArray()
            ))
        }
        return connections
    }
}

@MainActor
@Perceptible
public class ConnectionListViewModel: BaseViewModel {
    public var searchText = "" {
        didSet {
            dataModel.searchText = searchText
        }
    }

    public var isSearching = false

    public var connectionStateFilter: ConnectionStateFilter {
        didSet {
            commandClient.connectionStateFilter = connectionStateFilter
            commandClient.filterConnectionsNow()
            saveStateFilterTask?.cancel()
            saveStateFilterTask = Task {
                await SharedPreferences.connectionStateFilter.set(connectionStateFilter.rawValue)
            }
        }
    }

    public var connectionSort: ConnectionSort {
        didSet {
            commandClient.connectionSort = connectionSort
            commandClient.filterConnectionsNow()
            saveSortTask?.cancel()
            saveSortTask = Task {
                await SharedPreferences.connectionSort.set(connectionSort.rawValue)
            }
        }
    }

    public let commandClient = CommandClient([.connections])
    @PerceptionIgnored public private(set) var dataModel: ConnectionDataModel!

    @PerceptionIgnored private var connectTask: Task<Void, Never>?
    @PerceptionIgnored private var saveStateFilterTask: Task<Void, Never>?
    @PerceptionIgnored private var saveSortTask: Task<Void, Never>?

    override public init() {
        connectionStateFilter = .active
        connectionSort = .byDate
        super.init()
        dataModel = ConnectionDataModel(commandClient: commandClient)
    }

    public func toggleSearch() {
        isSearching.toggle()
        if !isSearching {
            searchText = ""
        }
    }

    public func connect() {
        commandClient.connect()

        if Variant.screenshotMode {
            dataModel.finishLoading()
            return
        }

        connectTask?.cancel()
        connectTask = Task { @MainActor [weak self] in
            guard let self else { return }
            await self.loadPreferences()
            if Task.isCancelled {
                return
            }
            self.connectTask = nil
        }
    }

    private func loadPreferences() async {
        let filter = await ConnectionStateFilter(rawValue: SharedPreferences.connectionStateFilter.get()) ?? .active
        let sort = await ConnectionSort(rawValue: SharedPreferences.connectionSort.get()) ?? .byDate
        connectionStateFilter = filter
        connectionSort = sort
    }

    public func disconnect() {
        commandClient.disconnect()
        connectTask?.cancel()
        connectTask = nil
        saveStateFilterTask = nil
        saveSortTask = nil
    }

    public func closeAllConnections() {
        do {
            try CommandTarget.standaloneClient().closeConnections()
        } catch {
            alert = AlertState(action: "close all connections", error: error)
        }
    }
}
