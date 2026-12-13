import Libbox
import Library
import Perception
import SwiftUI

@MainActor
@Perceptible
public class ConnectionDataModel {
    public private(set) var filteredConnections: [Connection] = []
    public private(set) var isLoading = true

    private let commandClient: CommandClient
    @PerceptionIgnored private var connectionsByID: [String: Connection] = [:]
    @PerceptionIgnored private var searchTerms: [ConnectionSearchTerm] = []

    func search(_ text: String) {
        searchTerms = text.isEmpty ? [] : text.components(separatedBy: " ").map(ConnectionSearchTerm.init)
        if let connections = commandClient.connections {
            updateFilteredConnections(connections)
        }
    }

    init(commandClient: CommandClient) {
        self.commandClient = commandClient
    }

    func observe() async {
        for await connections in Perceptions({ [commandClient] in commandClient.connections }) {
            if let connections {
                updateFilteredConnections(connections)
                finishLoading()
            }
        }
    }

    func finishLoading() {
        if isLoading {
            isLoading = false
        }
    }

    private func updateFilteredConnections(_ connections: [LibboxConnection]) {
        var rows: [Connection] = []
        rows.reserveCapacity(connections.count)
        for value in connections where value.outboundType != "dns" {
            guard searchTerms.allSatisfy({ $0.matches(value) }) else { continue }
            let id = value.id_
            if let row = connectionsByID[id] {
                row.update(value)
                rows.append(row)
            } else {
                rows.append(Connection(id: id, value: value))
            }
        }
        if !rows.elementsEqual(filteredConnections, by: { $0 === $1 }) {
            connectionsByID = Dictionary(uniqueKeysWithValues: rows.lazy.map { ($0.id, $0) })
            filteredConnections = rows
        }
    }
}

@MainActor
@Perceptible
public class ConnectionListViewModel: BaseViewModel {
    public var searchText = "" {
        didSet {
            dataModel.search(searchText)
        }
    }

    public var isSearching = false

    public var connectionStateFilter: ConnectionStateFilter {
        get { commandClient.connectionStateFilter }
        set {
            guard commandClient.connectionStateFilter != newValue else { return }
            commandClient.connectionStateFilter = newValue
            commandClient.filterConnectionsNow()
            saveStateFilterTask?.cancel()
            saveStateFilterTask = Task {
                await SharedPreferences.connectionStateFilter.set(newValue.rawValue)
            }
        }
    }

    public var connectionSort: ConnectionSort {
        get { commandClient.connectionSort }
        set {
            guard commandClient.connectionSort != newValue else { return }
            commandClient.connectionSort = newValue
            commandClient.filterConnectionsNow()
            saveSortTask?.cancel()
            saveSortTask = Task {
                await SharedPreferences.connectionSort.set(newValue.rawValue)
            }
        }
    }

    public let commandClient = CommandClient([.connections])
    public let dataModel: ConnectionDataModel

    @PerceptionIgnored private var saveStateFilterTask: Task<Void, Never>?
    @PerceptionIgnored private var saveSortTask: Task<Void, Never>?

    override public init() {
        dataModel = ConnectionDataModel(commandClient: commandClient)
        super.init()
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
        }
    }

    public func disconnect() {
        commandClient.disconnect()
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
