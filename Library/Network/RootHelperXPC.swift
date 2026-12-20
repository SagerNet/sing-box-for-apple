#if os(macOS)
    import Foundation
    import os

    private let logger = Logger(category: "RootHelperXPC")

    @objc(NeighborEntryResult) public class NeighborEntryResult: NSObject, NSSecureCoding {
        public static let supportsSecureCoding = true

        @objc public var address: String
        @objc public var macAddress: String
        @objc public var hostname: String

        public init(address: String, macAddress: String, hostname: String) {
            self.address = address
            self.macAddress = macAddress
            self.hostname = hostname
        }

        public required init?(coder: NSCoder) {
            address = coder.decodeObject(of: NSString.self, forKey: "address") as? String ?? ""
            macAddress = coder.decodeObject(of: NSString.self, forKey: "macAddress") as? String ?? ""
            hostname = coder.decodeObject(of: NSString.self, forKey: "hostname") as? String ?? ""
        }

        public func encode(with coder: NSCoder) {
            coder.encode(address as NSString, forKey: "address")
            coder.encode(macAddress as NSString, forKey: "macAddress")
            coder.encode(hostname as NSString, forKey: "hostname")
        }
    }

    @objc public protocol NeighborTableListenerProtocol {
        func updateNeighborTable(entries: NSArray)
    }

    @objc(CrashLogFileResult) public class CrashLogFileResult: NSObject, NSSecureCoding {
        public static let supportsSecureCoding = true

        @objc public var fileName: String
        @objc public var content: String
        @objc public var modificationDate: Date

        public init(fileName: String, content: String, modificationDate: Date) {
            self.fileName = fileName
            self.content = content
            self.modificationDate = modificationDate
        }

        public required init?(coder: NSCoder) {
            fileName = coder.decodeObject(of: NSString.self, forKey: "fileName") as? String ?? ""
            content = coder.decodeObject(of: NSString.self, forKey: "content") as? String ?? ""
            modificationDate = coder.decodeObject(of: NSDate.self, forKey: "modificationDate") as? Date ?? Date()
        }

        public func encode(with coder: NSCoder) {
            coder.encode(fileName as NSString, forKey: "fileName")
            coder.encode(content as NSString, forKey: "content")
            coder.encode(modificationDate as NSDate, forKey: "modificationDate")
        }
    }

    @objc(CrashArtifactsResult) public class CrashArtifactsResult: NSObject, NSSecureCoding {
        public static let supportsSecureCoding = true

        @objc public var crashLogs: [CrashLogFileResult] = []
        @objc public var reports: [ReportDirectoryResult] = []
        @objc public var helperNativeCrashData: Data?
        @objc public var extensionNativeCrashData: Data?

        override public init() {
            super.init()
        }

        public required init?(coder: NSCoder) {
            let logClasses = [NSArray.self, CrashLogFileResult.self] as [AnyClass]
            crashLogs = coder.decodeObject(of: logClasses, forKey: "crashLogs") as? [CrashLogFileResult] ?? []
            if coder.containsValue(forKey: "reports") {
                let reportClasses = [NSArray.self, ReportDirectoryResult.self] as [AnyClass]
                reports = coder.decodeObject(of: reportClasses, forKey: "reports") as? [ReportDirectoryResult] ?? []
            }
            helperNativeCrashData = coder.decodeObject(of: NSData.self, forKey: "helperNativeCrashData") as? Data
            extensionNativeCrashData = coder.decodeObject(of: NSData.self, forKey: "extensionNativeCrashData") as? Data
        }

        public func encode(with coder: NSCoder) {
            coder.encode(crashLogs as NSArray, forKey: "crashLogs")
            coder.encode(reports as NSArray, forKey: "reports")
            coder.encode(helperNativeCrashData as NSData?, forKey: "helperNativeCrashData")
            coder.encode(extensionNativeCrashData as NSData?, forKey: "extensionNativeCrashData")
        }
    }

    @objc(OOMReportFileResult) public class ReportFileResult: NSObject, NSSecureCoding {
        public static let supportsSecureCoding = true

        @objc public var name: String
        @objc public var data: Data

        public init(name: String, data: Data) {
            self.name = name
            self.data = data
        }

        public required init?(coder: NSCoder) {
            name = coder.decodeObject(of: NSString.self, forKey: "name") as? String ?? ""
            data = coder.decodeObject(of: NSData.self, forKey: "data") as? Data ?? Data()
        }

        public func encode(with coder: NSCoder) {
            coder.encode(name as NSString, forKey: "name")
            coder.encode(data as NSData, forKey: "data")
        }
    }

    @objc(OOMReportDirectoryResult) public class ReportDirectoryResult: NSObject, NSSecureCoding {
        public static let supportsSecureCoding = true

        @objc public var directoryName: String
        @objc public var files: [ReportFileResult] = []

        public init(directoryName: String, files: [ReportFileResult]) {
            self.directoryName = directoryName
            self.files = files
        }

        public required init?(coder: NSCoder) {
            directoryName = coder.decodeObject(of: NSString.self, forKey: "directoryName") as? String ?? ""
            let fileClasses = [NSArray.self, ReportFileResult.self] as [AnyClass]
            files = coder.decodeObject(of: fileClasses, forKey: "files") as? [ReportFileResult] ?? []
        }

        public func encode(with coder: NSCoder) {
            coder.encode(directoryName as NSString, forKey: "directoryName")
            coder.encode(files as NSArray, forKey: "files")
        }
    }

    @objc(OOMReportArtifactsResult) public class OOMReportArtifactsResult: NSObject, NSSecureCoding {
        public static let supportsSecureCoding = true

        @objc public var reports: [ReportDirectoryResult] = []

        override public init() {
            super.init()
        }

        public required init?(coder: NSCoder) {
            let reportClasses = [NSArray.self, ReportDirectoryResult.self] as [AnyClass]
            reports = coder.decodeObject(of: reportClasses, forKey: "reports") as? [ReportDirectoryResult] ?? []
        }

        public func encode(with coder: NSCoder) {
            coder.encode(reports as NSArray, forKey: "reports")
        }
    }

    @objc public protocol RootHelperProtocol: ShellHelperProtocol {
        func getWorkingDirectorySize(reply: @escaping (Int64, NSError?) -> Void)
        func cleanWorkingDirectory(reply: @escaping (NSError?) -> Void)
        func startNeighborMonitor(callbackEndpoint: NSXPCListenerEndpoint, reply: @escaping (NSError?) -> Void)
        func closeNeighborMonitor(reply: @escaping (NSError?) -> Void)
        func registerMyInterface(name: String, reply: @escaping (NSError?) -> Void)
        func collectAllCrashArtifacts(reply: @escaping (CrashArtifactsResult?, NSError?) -> Void)
        func collectOOMReportArtifacts(reply: @escaping (OOMReportArtifactsResult?, NSError?) -> Void)
        func promoteOOMDraft(reply: @escaping (NSError?) -> Void)
        func triggerGoCrash(reply: @escaping (NSError?) -> Void)
        func triggerNativeCrash(reply: @escaping (NSError?) -> Void)
        func installUpdatePackage(package: FileHandle, reply: @escaping (NSError?) -> Void)
    }

    public enum RootHelperXPC {
        public static func configureInterface(_ interface: NSXPCInterface) {
            ShellHelperXPC.configureInterface(interface)

            let crashArtifactClasses = NSSet(array: [
                CrashArtifactsResult.self, NSArray.self, CrashLogFileResult.self, ReportDirectoryResult.self, ReportFileResult.self, NSData.self,
            ]) as! Set<AnyHashable>
            interface.setClasses(
                crashArtifactClasses,
                for: #selector(RootHelperProtocol.collectAllCrashArtifacts(reply:)),
                argumentIndex: 0,
                ofReply: true
            )
            let oomArtifactClasses = NSSet(array: [
                OOMReportArtifactsResult.self, NSArray.self, ReportDirectoryResult.self, ReportFileResult.self, NSData.self,
            ]) as! Set<AnyHashable>
            interface.setClasses(
                oomArtifactClasses,
                for: #selector(RootHelperProtocol.collectOOMReportArtifacts(reply:)),
                argumentIndex: 0,
                ofReply: true
            )
            let endpointClasses = NSSet(array: [NSXPCListenerEndpoint.self]) as! Set<AnyHashable>
            interface.setClasses(
                endpointClasses,
                for: #selector(RootHelperProtocol.startNeighborMonitor(callbackEndpoint:reply:)),
                argumentIndex: 0,
                ofReply: false
            )
            let fileHandleClasses = NSSet(array: [FileHandle.self]) as! Set<AnyHashable>
            interface.setClasses(
                fileHandleClasses,
                for: #selector(RootHelperProtocol.installUpdatePackage(package:reply:)),
                argumentIndex: 0,
                ofReply: false
            )
        }

        public static func configureListenerInterface(_ interface: NSXPCInterface) {
            let entryClasses = NSSet(array: [NSArray.self, NeighborEntryResult.self]) as! Set<AnyHashable>
            interface.setClasses(
                entryClasses,
                for: #selector(NeighborTableListenerProtocol.updateNeighborTable(entries:)),
                argumentIndex: 0,
                ofReply: false
            )
        }
    }

    public final class RootHelperClient: MachServiceClient {
        public static let shared = RootHelperClient()

        private init() {
            let interface = NSXPCInterface(with: RootHelperProtocol.self)
            RootHelperXPC.configureInterface(interface)
            super.init(
                machServiceName: AppConfiguration.rootHelperMachService,
                remoteInterface: interface,
                logger: logger
            )
        }

        public func findConnectionOwner(
            ipProtocol: Int32,
            sourceAddress: String,
            sourcePort: Int32,
            destinationAddress: String,
            destinationPort: Int32
        ) throws -> ConnectionOwnerResult {
            try call("findConnectionOwner") { proxy, reply in
                (proxy as! RootHelperProtocol).findConnectionOwner(
                    ipProtocol: ipProtocol,
                    sourceAddress: sourceAddress,
                    sourcePort: sourcePort,
                    destinationAddress: destinationAddress,
                    destinationPort: destinationPort,
                    reply: reply
                )
            }
        }

        public func getWorkingDirectorySize() throws -> Int64 {
            try call("getWorkingDirectorySize") { proxy, reply in
                (proxy as! RootHelperProtocol).getWorkingDirectorySize { size, error in
                    reply(size as Int64?, error)
                }
            }
        }

        public func cleanWorkingDirectory() throws {
            try callVoid("cleanWorkingDirectory") { proxy, reply in
                (proxy as! RootHelperProtocol).cleanWorkingDirectory(reply: reply)
            }
        }

        public func startNeighborMonitor(callbackEndpoint: NSXPCListenerEndpoint) throws {
            try callVoid("startNeighborMonitor") { proxy, reply in
                (proxy as! RootHelperProtocol).startNeighborMonitor(callbackEndpoint: callbackEndpoint, reply: reply)
            }
        }

        public func closeNeighborMonitor() throws {
            try callVoid("closeNeighborMonitor") { proxy, reply in
                (proxy as! RootHelperProtocol).closeNeighborMonitor(reply: reply)
            }
        }

        public func registerMyInterface(name: String) throws {
            try callVoid("registerMyInterface") { proxy, reply in
                (proxy as! RootHelperProtocol).registerMyInterface(name: name, reply: reply)
            }
        }

        public func collectAllCrashArtifacts() throws -> CrashArtifactsResult {
            try call("collectAllCrashArtifacts") { proxy, reply in
                (proxy as! RootHelperProtocol).collectAllCrashArtifacts(reply: reply)
            }
        }

        public func collectOOMReportArtifacts() throws -> OOMReportArtifactsResult {
            try call("collectOOMReportArtifacts") { proxy, reply in
                (proxy as! RootHelperProtocol).collectOOMReportArtifacts(reply: reply)
            }
        }

        public func promoteOOMDraft() throws {
            try callVoid("promoteOOMDraft") { proxy, reply in
                (proxy as! RootHelperProtocol).promoteOOMDraft(reply: reply)
            }
        }

        public func triggerGoCrash() throws {
            try callVoid("triggerGoCrash") { proxy, reply in
                (proxy as! RootHelperProtocol).triggerGoCrash(reply: reply)
            }
        }

        public func triggerNativeCrash() throws {
            try callVoid("triggerNativeCrash") { proxy, reply in
                (proxy as! RootHelperProtocol).triggerNativeCrash(reply: reply)
            }
        }

        public func installUpdatePackage(package: FileHandle) throws {
            try callVoid("installUpdatePackage", timeout: .seconds(600)) { proxy, reply in
                (proxy as! RootHelperProtocol).installUpdatePackage(package: package, reply: reply)
            }
        }
    }
#endif
