import Foundation
import Libbox
import Library
import os

private let logger = Logger(category: "RootHelper")

private func resolveShell(_ hint: String) -> String {
    let fileManager = FileManager.default
    if !hint.isEmpty, fileManager.isExecutableFile(atPath: hint) {
        return hint
    }
    for candidate in JailbreakConfiguration.shellCandidates where fileManager.isExecutableFile(atPath: candidate) {
        return candidate
    }
    return "/bin/sh"
}

private func resolveHomeDirectory(_ hint: String) -> String {
    let fileManager = FileManager.default
    var isDirectory: ObjCBool = false
    var candidates: [String] = []
    if !hint.isEmpty {
        if let roothideRoot = JailbreakConfiguration.roothideRoot {
            candidates.append(roothideRoot + hint)
        }
        candidates.append(hint)
    }
    candidates += ["/var/root", "/var/mobile", "/"]
    for candidate in candidates where fileManager.fileExists(atPath: candidate, isDirectory: &isDirectory) && isDirectory.boolValue {
        return candidate
    }
    return "/"
}

final class IOSRootHelperService: NSObject {
    private var listener: NSXPCListener?
    private let shellSessionManager = ShellSessionManager(
        resolveShell: resolveShell,
        resolveHomeDirectory: resolveHomeDirectory
    )
    private let bridgeSessionManager = BridgeSessionManager()

    func start() {
        let machListener = XPCMachServiceBridge.makeListener(machServiceName: AppConfiguration.rootHelperMachService)
        machListener.delegate = self
        machListener.resume()
        listener = machListener
        logger.info("listening on \(AppConfiguration.rootHelperMachService, privacy: .public)")
    }
}

extension IOSRootHelperService: NSXPCListenerDelegate {
    func listener(_: NSXPCListener, shouldAcceptNewConnection newConnection: NSXPCConnection) -> Bool {
        // No peer check: the mach service is reachable only by processes holding the
        // mach-lookup global-name exception, which on the device is only our extension.
        let exportedInterface = NSXPCInterface(with: ShellHelperProtocol.self)
        ShellHelperXPC.configureInterface(exportedInterface)
        newConnection.exportedInterface = exportedInterface
        newConnection.exportedObject = self
        let owner = ObjectIdentifier(newConnection)
        newConnection.invalidationHandler = { [weak self] in
            self?.shellSessionManager.reap(owner: owner)
            self?.bridgeSessionManager.reap(owner: owner)
        }
        newConnection.resume()
        return true
    }
}

extension IOSRootHelperService: ShellHelperProtocol {
    func getVersion(reply: @escaping (String) -> Void) {
        reply(Bundle.main.version)
    }

    func findConnectionOwner(
        ipProtocol: Int32,
        sourceAddress: String,
        sourcePort: Int32,
        destinationAddress: String,
        destinationPort: Int32,
        reply: @escaping (ConnectionOwnerResult?, NSError?) -> Void
    ) {
        guard let result = ConnectionOwnerLookup.find(
            ipProtocol: ipProtocol,
            sourceAddress: sourceAddress,
            sourcePort: sourcePort,
            destinationAddress: destinationAddress,
            destinationPort: destinationPort
        ) else {
            reply(nil, NSError(domain: "RootHelper", code: -1, userInfo: [
                NSLocalizedDescriptionKey: "Connection owner not found",
            ]))
            return
        }
        reply(ConnectionOwnerResult(
            userId: result.userId,
            userName: result.userName,
            processPaths: result.processPaths
        ), nil)
    }

    func openShellSession(
        user: PlatformUserPayload,
        command: String,
        environ: NSArray,
        term: String,
        rows: Int32,
        cols: Int32,
        replyWithHandles reply: @escaping (FileHandle?, FileHandle?, String?, NSError?) -> Void
    ) {
        guard let currentConnection = NSXPCConnection.current() else {
            reply(nil, nil, nil, NSError(domain: "RootHelper", code: -1, userInfo: [
                NSLocalizedDescriptionKey: "no current XPC connection",
            ]))
            return
        }
        do {
            let session = try shellSessionManager.open(
                owner: ObjectIdentifier(currentConnection),
                user: user,
                command: command,
                environ: environ.compactMap { $0 as? String },
                term: term,
                rows: rows,
                cols: cols
            )
            reply(session.fileHandle, session.stderrHandle, session.handle, nil)
        } catch {
            logger.error("openShellSession: \(error.localizedDescription, privacy: .public)")
            reply(nil, nil, nil, error as NSError)
        }
    }

    func signalShellSession(handle: String, signal sig: Int32, reply: @escaping (NSError?) -> Void) {
        do {
            try shellSessionManager.signal(handle: handle, signal: sig)
            reply(nil)
        } catch {
            reply(error as NSError)
        }
    }

    func waitShellSession(handle: String, reply: @escaping (Int32, NSError?) -> Void) {
        DispatchQueue.global().async { [weak self] in
            guard let self else {
                reply(255, NSError(domain: "RootHelper", code: -1, userInfo: [
                    NSLocalizedDescriptionKey: "service deallocated",
                ]))
                return
            }
            do {
                let exitStatus = try shellSessionManager.wait(handle: handle)
                reply(exitStatus, nil)
            } catch {
                logger.error("waitShellSession: handle \(handle, privacy: .public) failed: \(error.localizedDescription, privacy: .public)")
                reply(255, error as NSError)
            }
        }
    }

    func closeShellSession(handle: String, reply: @escaping (NSError?) -> Void) {
        do {
            try shellSessionManager.close(handle: handle)
            reply(nil)
        } catch {
            reply(error as NSError)
        }
    }

    func createBridgeService(
        bridgeName: String,
        mtu: Int32,
        inet4Port: String,
        inet6Port: String,
        interfaceName: String,
        reply: @escaping (FileHandle?, NSString?, Bool, NSString?, NSError?) -> Void
    ) {
        guard let currentConnection = NSXPCConnection.current() else {
            reply(nil, nil, false, nil, NSError(domain: "RootHelper", code: -1, userInfo: [
                NSLocalizedDescriptionKey: "no current XPC connection",
            ]))
            return
        }
        let options = BridgeOptions(
            bridgeName: bridgeName,
            mtu: mtu,
            inet4Port: inet4Port,
            inet6Port: inet6Port,
            interface: interfaceName,
            ruleIndex: 0,
            routeTable: 0
        )
        do {
            let (handle, session) = try bridgeSessionManager.create(owner: ObjectIdentifier(currentConnection), options: options)
            logger.info("createBridgeService: \(session.name(), privacy: .public)")
            let fileHandle = FileHandle(fileDescriptor: session.fileDescriptor(), closeOnDealloc: false)
            reply(fileHandle, session.name() as NSString, session.inet6Active(), handle as NSString, nil)
        } catch {
            logger.error("createBridgeService: \(error.localizedDescription, privacy: .public)")
            reply(nil, nil, false, nil, error as NSError)
        }
    }

    func setBridgeEgress(handle: String, egress: String, reply: @escaping (NSError?) -> Void) {
        guard let session = bridgeSessionManager.session(handle: handle) else {
            reply(NSError(domain: "RootHelper", code: -1, userInfo: [
                NSLocalizedDescriptionKey: "bridge session not found",
            ]))
            return
        }
        do {
            try session.setEgress(egress)
            reply(nil)
        } catch {
            reply(error as NSError)
        }
    }

    func closeBridgeService(handle: String, reply: @escaping (NSError?) -> Void) {
        guard let currentConnection = NSXPCConnection.current() else {
            reply(nil)
            return
        }
        bridgeSessionManager.close(owner: ObjectIdentifier(currentConnection), handle: handle)
        reply(nil)
    }

    func readSystemSSHHostKey(reply: @escaping (NSString?, NSError?) -> Void) {
        do {
            let keyData = try String(contentsOfFile: JailbreakConfiguration.systemSSHHostKeyPath, encoding: .utf8)
            reply(keyData as NSString, nil)
        } catch {
            reply(nil, error as NSError)
        }
    }
}
