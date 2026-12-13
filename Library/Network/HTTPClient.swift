import Foundation
import Libbox

public class HTTPClient {
    private static var userAgent: String {
        var userAgent = Variant.applicationName
        userAgent += " (sing-box "
        userAgent += version()
        userAgent += "; language "
        userAgent += Locale.current.identifier
        userAgent += ")"
        return userAgent
    }

    private let client: HTTPClientRef

    public init() {
        client = newHTTPClient()!
        client.modernTLS()
    }

    public init(_ client: HTTPClientRef) {
        self.client = client
        client.modernTLS()
    }

    public func getString(_ url: String?, headers: [String: String] = [:]) throws -> String {
        #if DEBUG
            precondition(!Thread.isMainThread, "HTTPClient.getString(...) must not be called on the main thread")
        #endif
        let request = client.newRequest()!
        request.setUserAgent(HTTPClient.userAgent)
        for (key, value) in headers {
            request.setHeader(key, value)
        }
        try request.setURL(url ?? "")
        let response = try request.execute()!
        return try response.getContent()
    }

    public func getStringAsync(_ url: String?) async throws -> String {
        try await Self.getStringAsync(url)
    }

    public static func getStringAsync(_ url: String?) async throws -> String {
        try await BlockingIO.run {
            try HTTPClient().getString(url)
        }
    }

    public func writeTo(_ url: String?, path: String, progress: ((Int64, Int64) -> Void)? = nil) throws {
        #if DEBUG
            precondition(!Thread.isMainThread, "HTTPClient.writeTo(...) must not be called on the main thread")
        #endif
        let request = client.newRequest()!
        request.setUserAgent(HTTPClient.userAgent)
        try request.setURL(url ?? "")
        let response = try request.execute()!
        if let progress {
            let handler = WriteToProgressHandler(progress)
            try response.writeToWithProgress(path, handler)
        } else {
            try response.writeTo(path)
        }
    }

    public static func writeToAsync(_ url: String?, path: String, progress: ((Int64, Int64) -> Void)? = nil) async throws {
        try await BlockingIO.run {
            try HTTPClient().writeTo(url, path: path, progress: progress)
        }
    }

    deinit {
        client.close()
    }
}

private final class WriteToProgressHandler: HTTPResponseWriteToProgressHandler, @unchecked Sendable {
    private let handler: (Int64, Int64) -> Void

    init(_ handler: @escaping (Int64, Int64) -> Void) {
        self.handler = handler
    }

    func update(_ progress: Int64, _ total: Int64) {
        handler(progress, total)
    }
}
