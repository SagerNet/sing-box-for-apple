import Foundation
import Libbox

public struct TaildropSendFile: Identifiable, @unchecked Sendable {
    public let id = UUID()
    public let name: String
    public let size: Int64
    public var sentBytes: Int64 = 0
    public var completed = false

    private let handle: FileHandle
    private let access = NSLock()

    public init(_ url: URL, name: String) throws {
        let values = try url.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey])
        if values.isDirectory == true {
            throw NSError(domain: "Taildrop", code: 0, userInfo: [
                NSLocalizedDescriptionKey: "Taildrop cannot send the folder \(url.lastPathComponent)",
            ])
        }
        guard let fileSize = values.fileSize else {
            throw NSError(domain: "Taildrop", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "\(url.lastPathComponent) is not a regular file",
            ])
        }
        var fileName = (name as NSString).lastPathComponent
        if fileName.isEmpty {
            fileName = url.lastPathComponent
        }
        self.name = fileName
        size = Int64(fileSize)
        handle = try FileHandle(forReadingFrom: url)
    }

    fileprivate func read(upToCount count: Int) throws -> Data {
        access.lock()
        defer { access.unlock() }
        return try handle.read(upToCount: count) ?? Data()
    }

    public func close() {
        access.lock()
        defer { access.unlock() }
        try? handle.close()
    }
}

struct TaildropUpload: TaildropSendHandler {
    let files: [TaildropSendFile]
    let progress: @Sendable (Int32, Int64, Bool) -> Void

    func readChunk(_ fileIndex: Int32, _ maxBytes: Int32) async throws -> Data {
        try await BlockingIO.run {
            try files[Int(fileIndex)].read(upToCount: Int(maxBytes))
        }
    }

    func onProgress(_ fileIndex: Int32, _ sentBytes: Int64) {
        progress(fileIndex, sentBytes, false)
    }

    func onFileCompleted(_ fileIndex: Int32, _ sentBytes: Int64) {
        progress(fileIndex, sentBytes, true)
    }
}

extension CommandTarget {
    public static func sendTaildropFiles(
        endpointTag: String,
        peerStableID: String,
        files: [TaildropSendFile],
        onProgress: @escaping @Sendable (Int32, Int64, Bool) -> Void
    ) async throws {
        defer { files.forEach { $0.close() } }
        let options = TaildropSendOptions(
            endpointTag: endpointTag,
            peerStableID: peerStableID,
            files: files.map { TaildropOutgoingFile(name: $0.name, size: $0.size) }
        )
        let handler = TaildropUpload(files: files, progress: onProgress)
        try await standaloneClient().sendTaildropFiles(options, handler)
    }
}
