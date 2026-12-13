import Foundation
import Libbox
import Library
import Perception
import SwiftUI

#if !os(tvOS)

    public struct TaildropFileData: Identifiable, Equatable {
        public let name: String
        public let size: Int64
        public let senderName: String
        public let modifiedAt: Int64

        public var id: String {
            name
        }
    }

    public struct TaildropReceivingFileData: Identifiable, Equatable {
        public let name: String
        public let size: Int64
        public let receivedBytes: Int64
        public let senderID: String
        public let senderName: String

        public var id: String {
            senderID + "/" + name
        }
    }

    @MainActor
    @Perceptible
    public final class TaildropInboxViewModel: BaseViewModel {
        public struct Inbox: Equatable {
            public var files: [TaildropFileData] = []
            public var receiving: [TaildropReceivingFileData] = []
            public var received = false
        }

        public private(set) var inboxes: [String: Inbox] = [:]

        @PerceptionIgnored private var subscriptions: [String: TaildropInboxSubscription] = [:]
        @PerceptionIgnored private var subscriptionIDs: [String: UUID] = [:]
        @PerceptionIgnored private var retainCounts: [String: Int] = [:]

        override public init() {
            super.init()
            _ = Self.temporaryCleanup
        }

        deinit {
            for subscription in subscriptions.values {
                try? subscription.close()
            }
        }

        public func inbox(endpointTag: String) -> Inbox {
            inboxes[endpointTag] ?? Inbox()
        }

        public func open(endpointTag: String) {
            retainCounts[endpointTag, default: 0] += 1
            guard retainCounts[endpointTag] == 1 else { return }
            let subscriptionID = UUID()
            subscriptionIDs[endpointTag] = subscriptionID
            let handler = InboxHandler(self, endpointTag: endpointTag, subscriptionID: subscriptionID)
            Task { [weak self] in
                do {
                    let subscription = try await Task.detached {
                        try CommandTarget.standaloneClient().subscribeTaildropInbox(endpointTag, handler)
                    }.value
                    guard let self, subscriptionIDs[endpointTag] == subscriptionID else {
                        await BlockingIO.run { try? subscription?.close() }
                        return
                    }
                    if let subscription {
                        subscriptions[endpointTag] = subscription
                    }
                } catch {
                    guard let self, subscriptionIDs[endpointTag] == subscriptionID else { return }
                    alert = AlertState(action: "subscribe Taildrop inbox", error: error)
                }
            }
            markRead(endpointTag: endpointTag)
        }

        public func close(endpointTag: String) {
            guard let count = retainCounts[endpointTag] else { return }
            if count > 1 {
                retainCounts[endpointTag] = count - 1
                return
            }
            retainCounts.removeValue(forKey: endpointTag)
            drop(endpointTag: endpointTag)
        }

        private func drop(endpointTag: String) {
            subscriptionIDs.removeValue(forKey: endpointTag)
            if let subscription = subscriptions.removeValue(forKey: endpointTag) {
                Task {
                    await BlockingIO.run { try? subscription.close() }
                }
            }
            inboxes.removeValue(forKey: endpointTag)
        }

        public func markRead(endpointTag: String) {
            Task {
                try? await Task.detached {
                    try CommandTarget.standaloneClient().markTaildropInboxRead(endpointTag)
                }.value
            }
        }

        public func cancelReceiving(endpointTag: String, senderID: String, name: String) async {
            do {
                try await Task.detached {
                    try CommandTarget.standaloneClient().cancelTaildropReceiving(endpointTag, senderID, name)
                }.value
            } catch {
                alert = AlertState(action: "cancel receiving file", error: error)
            }
        }

        public func delete(endpointTag: String, name: String) async {
            do {
                try await Task.detached {
                    try CommandTarget.standaloneClient().deleteTaildropFile(endpointTag, name)
                }.value
            } catch {
                alert = AlertState(action: "delete received file", error: error)
            }
        }

        public func deleteAll(endpointTag: String) async {
            let names = inbox(endpointTag: endpointTag).files.map(\.name)
            do {
                try await Task.detached {
                    let client = try CommandTarget.standaloneClient()
                    for name in names {
                        try client.deleteTaildropFile(endpointTag, name)
                    }
                }.value
            } catch {
                alert = AlertState(action: "delete received files", error: error)
            }
        }

        private static var temporaryRoot: URL {
            FileManager.default.temporaryDirectory.appendingPathComponent("taildrop", isDirectory: true)
        }

        private static let temporaryCleanup = Task<Void, Never> {
            let directory = temporaryRoot
            await BlockingIO.run {
                try? FileManager.default.removeItem(at: directory)
            }
        }

        public static func removeTemporaryFile(_ url: URL) async {
            let directory = url.deletingLastPathComponent()
            guard directory.deletingLastPathComponent().standardizedFileURL == temporaryRoot.standardizedFileURL else {
                return
            }
            await BlockingIO.run {
                try? FileManager.default.removeItem(at: directory)
            }
        }

        public static func downloadToTemporaryDirectory(
            endpointTag: String,
            name: String,
            onProgress: @escaping @Sendable (Double) -> Void
        ) async throws -> URL {
            await temporaryCleanup.value
            try Task.checkCancellation()
            let directory = temporaryRoot.appendingPathComponent(UUID().uuidString, isDirectory: true)
            let destination = directory.appendingPathComponent((name as NSString).lastPathComponent)
            let destinationPath = destination.path
            let completion = DownloadCompletion()
            let handler = DownloadHandler(onProgress: onProgress, completion: completion)
            let client = try CommandTarget.ownedStandaloneClient()
            do {
                return try await withTaskCancellationHandler {
                    try Task.checkCancellation()
                    try await BlockingIO.run {
                        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                    }
                    try Task.checkCancellation()
                    let session = try await BlockingIO.run {
                        try client.downloadTaildropFile(
                            endpointTag,
                            name,
                            destinationPath,
                            handler
                        )
                    }
                    do {
                        try Task.checkCancellation()
                        try await completion.wait()
                        try Task.checkCancellation()
                    } catch {
                        await BlockingIO.run { try? session?.close() }
                        throw error
                    }
                    await BlockingIO.run {
                        try? session?.close()
                        try? client.disconnect()
                    }
                    try Task.checkCancellation()
                    return destination
                } onCancel: {
                    completion.resolve(.failure(CancellationError()))
                    Task {
                        await BlockingIO.run { try? client.disconnect() }
                    }
                }
            } catch {
                await BlockingIO.run {
                    try? client.disconnect()
                    try? FileManager.default.removeItem(at: directory)
                }
                throw error
            }
        }

        private final class DownloadCompletion: @unchecked Sendable {
            private let access = NSLock()
            private var continuation: CheckedContinuation<Void, Error>?
            private var result: Result<Void, Error>?

            func resolve(_ newResult: Result<Void, Error>) {
                access.lock()
                guard result == nil else {
                    access.unlock()
                    return
                }
                result = newResult
                let pending = continuation
                continuation = nil
                access.unlock()
                pending?.resume(with: newResult)
            }

            func wait() async throws {
                try await withCheckedThrowingContinuation { newContinuation in
                    access.lock()
                    if let result {
                        access.unlock()
                        newContinuation.resume(with: result)
                        return
                    }
                    continuation = newContinuation
                    access.unlock()
                }
            }
        }

        private final class DownloadHandler: TaildropDownloadHandler, @unchecked Sendable {
            private let progress: @Sendable (Double) -> Void
            private let completion: DownloadCompletion

            init(onProgress: @escaping @Sendable (Double) -> Void, completion: DownloadCompletion) {
                progress = onProgress
                self.completion = completion
            }

            func onProgress(_ downloaded: Int64, _ total: Int64) {
                guard total > 0 else { return }
                progress(min(Double(downloaded) / Double(total), 1))
            }

            func onFinish(_ errorMessage: String) {
                guard !errorMessage.isEmpty else {
                    completion.resolve(.success(()))
                    return
                }
                completion.resolve(.failure(NSError(domain: "Taildrop", code: 0, userInfo: [
                    NSLocalizedDescriptionKey: errorMessage,
                ])))
            }
        }

        private final class InboxHandler: TaildropInboxHandler, @unchecked Sendable {
            private weak var viewModel: TaildropInboxViewModel?
            private let endpointTag: String
            private let subscriptionID: UUID

            init(_ viewModel: TaildropInboxViewModel?, endpointTag: String, subscriptionID: UUID) {
                self.viewModel = viewModel
                self.endpointTag = endpointTag
                self.subscriptionID = subscriptionID
            }

            func onInboxUpdate(_ update: TaildropInbox) {
                var inbox = Inbox()
                inbox.received = true
                inbox.files = update.files.map { file in
                    TaildropFileData(
                        name: file.name,
                        size: file.size,
                        senderName: file.senderName,
                        modifiedAt: file.modifiedAt
                    )
                }
                inbox.receiving = update.receiving.map { file in
                    TaildropReceivingFileData(
                        name: file.name,
                        size: file.size,
                        receivedBytes: file.receivedBytes,
                        senderID: file.senderID,
                        senderName: file.senderName
                    )
                }
                DispatchQueue.main.async { [self] in
                    guard let viewModel, viewModel.subscriptionIDs[endpointTag] == subscriptionID else { return }
                    viewModel.inboxes[endpointTag] = inbox
                    viewModel.markRead(endpointTag: endpointTag)
                }
            }

            func onError(_ message: String) {
                DispatchQueue.main.async { [self] in
                    guard let viewModel, viewModel.subscriptionIDs[endpointTag] == subscriptionID else { return }
                    viewModel.retainCounts.removeValue(forKey: endpointTag)
                    viewModel.drop(endpointTag: endpointTag)
                    if !message.isEmpty {
                        viewModel.alert = AlertState(errorMessage: message)
                    }
                }
            }
        }
    }

#endif
