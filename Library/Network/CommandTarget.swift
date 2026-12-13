import Foundation
import Libbox

public enum CommandTarget {
    private static let lock = NSLock()
    private static var activeRemoteServer: RemoteServer?
    /// One gRPC channel per remote session: standalone calls reuse it instead of
    /// paying a TCP+TLS handshake (and leaking the connection) on every action.
    private static var sharedRemoteClient: Libbox.CommandClient?

    public static var remoteServer: RemoteServer? {
        lock.lock()
        defer { lock.unlock() }
        return activeRemoteServer
    }

    public static func setRemoteServer(_ server: RemoteServer?) {
        lock.lock()
        let previousClient = sharedRemoteClient
        sharedRemoteClient = nil
        activeRemoteServer = server
        lock.unlock()
        if let previousClient {
            try? previousClient.disconnect()
        }
    }

    public static var isRemote: Bool {
        remoteServer != nil
    }

    public static func libboxOptions(_ server: RemoteServer) -> RemoteConnectionOptions {
        let options = newRemoteConnectionOptions()
        options.url = RemoteServer.connectURL(server.url)
        options.secret = server.secret
        return options
    }

    /// One-shot reachability probe for a draft (unsaved) server. Dials over the network
    /// and blocks until the probe completes, so it must run off the main thread.
    public static func probe(url: String, secret: String) -> Bool {
        let options = newRemoteConnectionOptions()
        options.url = RemoteServer.connectURL(url)
        options.secret = secret
        guard let client = try? newStandaloneRemoteCommandClient(options) else {
            return false
        }
        defer { try? client.disconnect() }
        return (try? client.getStartedAt()) != nil
    }

    /// Returns a client for one-shot calls and streamed sessions. In remote mode the
    /// client is shared for the whole session — callers must not disconnect it.
    public static func standaloneClient() throws -> Libbox.CommandClient {
        lock.lock()
        defer { lock.unlock() }
        guard let server = activeRemoteServer else {
            return newStandaloneCommandClient()!
        }
        if let client = sharedRemoteClient {
            return client
        }
        let client = try newStandaloneClient(for: server)
        sharedRemoteClient = client
        return client
    }

    /// Returns a dedicated client owned by the caller, who is responsible for
    /// disconnecting it (e.g. the SSH terminal closes its client on session end).
    public static func ownedStandaloneClient() throws -> Libbox.CommandClient {
        if let server = remoteServer {
            return try newStandaloneClient(for: server)
        }
        return newStandaloneCommandClient()!
    }

    private static func newStandaloneClient(for server: RemoteServer) throws -> Libbox.CommandClient {
        try newStandaloneRemoteCommandClient(libboxOptions(server))!
    }
}
