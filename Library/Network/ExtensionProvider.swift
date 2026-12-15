import Foundation
import Libbox
import NetworkExtension
#if os(iOS)
    import WidgetKit
#endif
#if os(macOS)
    import CoreLocation
#endif

open class ExtensionProvider: NEPacketTunnelProvider {
    private let stateLock = NSLock()
    private var storedCommandServer: CommandServer?
    public private(set) var commandServer: CommandServer? {
        get {
            stateLock.lock()
            defer {
                stateLock.unlock()
            }
            return storedCommandServer
        }
        set {
            stateLock.lock()
            defer {
                stateLock.unlock()
            }
            storedCommandServer = newValue
        }
    }

    private var platformInterface: ExtensionPlatformInterface?
    private var storedTunnelOptions: [String: NSObject]?
    public var tunnelOptions: [String: NSObject]? {
        get {
            stateLock.lock()
            defer {
                stateLock.unlock()
            }
            return storedTunnelOptions
        }
        set {
            stateLock.lock()
            defer {
                stateLock.unlock()
            }
            storedTunnelOptions = newValue
        }
    }

    private let serviceQueue = DispatchQueue(label: "io.nekohasekai.sfamt.service")
    private var serviceStopped = false
    private var startOptionsURL: URL?

    public struct OverridePreferences {
        public var includeAllNetworks: Bool = false
        public var systemProxyEnabled: Bool = true
        public var excludeDefaultRoute: Bool = false
        public var autoRouteUseSubRangesByDefault: Bool = false
        public var excludeAPNsRoute: Bool = false
    }

    public var overridePreferences: OverridePreferences?
    #if os(iOS)
        private var screenStateObserver: ScreenStateObserver?
    #endif
    #if os(iOS) || os(tvOS)
        private var profileUpdater: ExtensionProfileUpdater?
    #endif

    private func applyStartOptions(_ options: [String: NSObject]) throws {
        try ApplicationLocale.apply(options["locale"] as? String)
        tunnelOptions = options
        overridePreferences = OverridePreferences(
            includeAllNetworks: (options["includeAllNetworks"] as? NSNumber)?.boolValue ?? false,
            systemProxyEnabled: (options["systemProxyEnabled"] as? NSNumber)?.boolValue ?? true,
            excludeDefaultRoute: (options["excludeDefaultRoute"] as? NSNumber)?.boolValue ?? false,
            autoRouteUseSubRangesByDefault: (options["autoRouteUseSubRangesByDefault"] as? NSNumber)?.boolValue ?? false,
            excludeAPNsRoute: (options["excludeAPNsRoute"] as? NSNumber)?.boolValue ?? false
        )
    }

    private func platformMetadata() -> String {
        var metadata: [String: Any] = [:]
        #if !os(tvOS)
            var networkExtension: [String: Any] = [
                "includeAllNetworks": protocolConfiguration.includeAllNetworks,
                "excludeLocalNetworks": protocolConfiguration.excludeLocalNetworks,
                "enforceRoutes": protocolConfiguration.enforceRoutes,
            ]
            if #available(iOS 16.4, macOS 13.3, *) {
                networkExtension["excludeAPNs"] = protocolConfiguration.excludeAPNs
                networkExtension["excludeCellularServices"] = protocolConfiguration.excludeCellularServices
            }
            if #available(iOS 17.4, macOS 14.4, *) {
                networkExtension["excludeDeviceCommunication"] = protocolConfiguration.excludeDeviceCommunication
            }
            metadata["networkExtension"] = networkExtension
        #endif
        if let overridePreferences {
            metadata["profileOverride"] = [
                "systemProxyEnabled": overridePreferences.systemProxyEnabled,
                "excludeDefaultRoute": overridePreferences.excludeDefaultRoute,
                "autoRouteUseSubRangesByDefault": overridePreferences.autoRouteUseSubRangesByDefault,
                "excludeAPNsRoute": overridePreferences.excludeAPNsRoute,
            ]
        }
        return PlatformMetadata.json(metadata)
    }

    private func persistStartOptions(_ options: [String: NSObject]) throws {
        guard let startOptionsURL else {
            return
        }
        let data = try ExtensionStartOptions.encode(options)
        try data.write(to: startOptionsURL, options: .atomic)
    }

    private func loadPersistedStartOptions() throws -> [String: NSObject]? {
        guard let startOptionsURL, FileManager.default.fileExists(atPath: startOptionsURL.path) else {
            return nil
        }
        let data = try Data(contentsOf: startOptionsURL)
        return try ExtensionStartOptions.decode(data)
    }

    private func resolveStartOptions(_ startOptions: [String: NSObject]?) async throws -> [String: NSObject] {
        if let startOptions, startOptions["configContent"] as? String != nil {
            return startOptions
        }
        let persistedOptions: [String: NSObject]?
        do {
            persistedOptions = try loadPersistedStartOptions()
        } catch {
            throw ExtensionStartupError("(packet-tunnel) error: load start options: \(error.localizedDescription)")
        }
        guard var options = persistedOptions ?? (Variant.useSystemExtension ? nil : [:]) else {
            throw ExtensionStartupError("(packet-tunnel) error: missing start options")
        }
        if let startOptions {
            options.merge(startOptions) { _, new in new }
        }
        if Variant.useSystemExtension {
            return options
        }
        let profileID = await SharedPreferences.selectedProfileID.get()
        do {
            guard let profile = try await ProfileManager.get(profileID) else {
                throw ExtensionStartupError("missing selected profile")
            }
            if profile.type != .icloud {
                options["configContent"] = try await NSString(string: profile.readAsync())
                options["profileID"] = NSNumber(value: profileID)
            } else if let snapshotProfileID = options["profileID"] as? NSNumber, snapshotProfileID.int64Value != profileID {
                throw ExtensionStartupError("iCloud profile must be started from the app first")
            }
        } catch {
            throw ExtensionStartupError("(packet-tunnel) error: read profile: \(error.localizedDescription)")
        }
        await ExtensionStartOptions.populatePreferences(into: &options)
        return options
    }

    #if os(macOS)
        private var xpcListener: NSXPCListener?
        private var xpcService: CommandXPCService?
        private var locationManager: CLLocationManager?
        private var locationDelegate: stubLocationDelegate?
    #endif

    override public init() {
        prepareCrashSignalHandlers()
        #if os(macOS)
            if Variant.useSystemExtension {
                NativeCrashReporter.installForCurrentProcess(
                    basePath: FileManager.default.homeDirectoryForCurrentUser
                        .appendingPathComponent("NativeCrash")
                )
            } else {
                NativeCrashReporter.installForCurrentProcess()
            }
        #else
            NativeCrashReporter.installForCurrentProcess()
        #endif
        reinstallCrashSignalHandlers()
        super.init()
    }

    private func startSession(options startOptions: [String: NSObject]?) async throws {
        serviceStopped = false
        let basePath: String
        let workingPath: String
        let tempPath: String

        #if os(macOS)
            if Variant.useSystemExtension {
                let containerURL = FileManager.default.homeDirectoryForCurrentUser
                basePath = containerURL.path
                workingPath = containerURL.appendingPathComponent("Working").path
                tempPath = containerURL.appendingPathComponent("Temp").path
            } else {
                basePath = FilePath.sharedDirectory.relativePath
                workingPath = FilePath.workingDirectory.relativePath
                tempPath = FilePath.cacheDirectory.relativePath
            }
        #else
            basePath = FilePath.sharedDirectory.relativePath
            workingPath = FilePath.workingDirectory.relativePath
            tempPath = FilePath.cacheDirectory.relativePath
        #endif

        startOptionsURL = URL(fileURLWithPath: basePath).appendingPathComponent(ExtensionStartOptions.snapshotFileName)

        let effectiveOptions = try await resolveStartOptions(startOptions)
        try applyStartOptions(effectiveOptions)
        if effectiveOptions["configContent"] == nil {
            throw ExtensionStartupError("(packet-tunnel) error: missing configContent in tunnel options")
        }
        do {
            try persistStartOptions(effectiveOptions)
        } catch {
            throw ExtensionStartupError("(packet-tunnel) error: persist start options: \(error.localizedDescription)")
        }
        #if os(tvOS)
            let commandServerListenPort = (effectiveOptions["commandServerPort"] as? NSNumber)?.int32Value ?? 0
            let commandServerSecret = effectiveOptions["commandServerSecret"] as? String ?? ""
        #else
            let commandServerListenPort: Int32 = 0
            let commandServerSecret = ""
        #endif

        #if os(macOS)
            let oomKillerEnabled = (effectiveOptions["oomKillerEnabled"] as? NSNumber)?.boolValue ?? false
            let oomMemoryLimitMB = (effectiveOptions["oomMemoryLimitMB"] as? NSNumber)?.int64Value ?? 0
            let oomKillerDisabled = !((effectiveOptions["oomKillerKillConnections"] as? NSNumber)?.boolValue ?? false)
        #else
            let oomKillerEnabled = true
            let oomMemoryLimitMB: Int64 = 0
            let oomKillerDisabled = false
        #endif

        let options = SetupOptions(
            basePath: basePath,
            workingPath: workingPath,
            tempPath: tempPath,
            crashReportSource: "NetworkExtension",
            platformMetadata: platformMetadata(),
            commandServerListenPort: commandServerListenPort,
            commandServerSecret: commandServerSecret,
            logMaxLines: 3000,
            debug: Variant.inDebug,
            oomKillerEnabled: oomKillerEnabled,
            oomKillerDisabled: oomKillerDisabled,
            oomMemoryLimit: oomMemoryLimitMB * 1024 * 1024,
            powerReportEnabled: (effectiveOptions["powerReportEnabled"] as? NSNumber)?.boolValue ?? false
        )

        do {
            try setup(options)
        } catch {
            throw ExtensionStartupError("(packet-tunnel) error: setup service: \(error.localizedDescription)")
        }
        promoteOOMDraft()
        discardPowerReportDraft()

        let platformInterface = ExtensionPlatformInterface(self)
        self.platformInterface = platformInterface

        do {
            commandServer = try newCommandServer(platformInterface, platformInterface)
        } catch {
            throw ExtensionStartupError("(packet-tunnel): create command server error: \(error.localizedDescription)")
        }
        do {
            try commandServer!.start()
        } catch {
            throw ExtensionStartupError("(packet-tunnel): start command server error: \(error.localizedDescription)")
        }

        #if os(macOS)
            if Variant.useSystemExtension {
                let service = CommandXPCService(socketPath: basePath + "/command.sock")
                let listener = NSXPCListener(machServiceName: AppConfiguration.systemExtensionMachServiceName)
                service.commandServer = commandServer
                listener.delegate = service
                xpcService = service
                xpcListener = listener
                listener.resume()
            }
        #endif
        try startService()
    }

    override open func startTunnel(options startOptions: [String: NSObject]?) async throws {
        do {
            try await startSession(options: startOptions)
        } catch {
            await closeSession(startError: error)
            throw error
        }
        writeMessage("(packet-tunnel): Here I stand")
        #if os(iOS) || os(tvOS)
            let profileUpdater = ExtensionProfileUpdater(self)
            self.profileUpdater = profileUpdater
            profileUpdater.check()
        #endif
        #if os(iOS)
            if let commandServer {
                screenStateObserver = ScreenStateObserver(commandServer: commandServer) {
                    profileUpdater.check()
                }
            }
        #endif
        #if os(macOS)
            xpcService?.markServiceReady()
        #endif
        #if os(iOS)
            if #available(iOS 18.0, *) {
                ControlCenter.shared.reloadControls(ofKind: ExtensionProfile.controlKind)
            }
        #endif
    }

    func writeMessage(_ message: String, level: LogLevel = .error) {
        if let commandServer {
            commandServer.writeMessage(Int32(level.rawValue), message)
        }
    }

    private func startService() throws {
        guard let commandServer else {
            throw ExtensionStartupError("(packet-tunnel) error: command server stopped")
        }
        guard let configContent = tunnelOptions?["configContent"] as? String else {
            throw ExtensionStartupError("(packet-tunnel) error: missing configContent in tunnel options")
        }

        do {
            try commandServer.startOrReloadService(configContent, OverrideOptions(autoRedirect: false, includePackage: [], excludePackage: []))
        } catch {
            throw ExtensionStartupError("(packet-tunnel) error: start service: \(error.localizedDescription)")
        }
        #if os(macOS)
            if !Variant.useSystemExtension, commandServer.needWIFIState() {
                locationManager = CLLocationManager()
                locationDelegate = stubLocationDelegate()
                locationManager!.delegate = locationDelegate
                locationManager!.requestLocation()
            }
        #endif
    }

    #if os(macOS)

        class stubLocationDelegate: NSObject, CLLocationManagerDelegate {
            func locationManagerDidChangeAuthorization(_: CLLocationManager) {}

            func locationManager(_: CLLocationManager, didUpdateLocations _: [CLLocation]) {}

            func locationManager(_: CLLocationManager, didFailWithError _: Error) {}
        }

    #endif

    func stopService() {
        do {
            try commandServer?.closeService()
        } catch {
            writeMessage("(packet-tunnel) stop service: \(error.localizedDescription)")
        }
        platformInterface?.reset()
    }

    private func runOnServiceQueue<T>(_ body: @escaping () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { continuation in
            serviceQueue.async {
                continuation.resume(with: Result { try body() })
            }
        }
    }

    private func reloadServiceLocked() throws {
        if serviceStopped {
            throw ExtensionStartupError("(packet-tunnel) error: service stopped")
        }
        writeMessage("(packet-tunnel) reloading service")
        reasserting = true
        defer {
            reasserting = false
        }
        try startService()
    }

    func reloadService() async throws {
        try await runOnServiceQueue { [self] in
            try reloadServiceLocked()
        }
    }

    func reloadService(configContent: String, profileID: Int64, isCurrent: @escaping () -> Bool) async throws {
        try await runOnServiceQueue { [self] in
            guard !serviceStopped, isCurrent(), var options = tunnelOptions, (options["profileID"] as? NSNumber)?.int64Value == profileID else {
                throw CancellationError()
            }
            options["configContent"] = NSString(string: configContent)
            try persistStartOptions(options)
            tunnelOptions = options
            try reloadServiceLocked()
        }
    }

    override open func stopTunnel(with reason: NEProviderStopReason) async {
        writeMessage("(packet-tunnel) stopping, reason: \(reason)")
        #if os(iOS)
            screenStateObserver?.cancel()
            screenStateObserver = nil
        #endif
        #if os(iOS) || os(tvOS)
            profileUpdater?.cancel()
            profileUpdater = nil
        #endif
        #if os(iOS)
            if #available(iOS 18.0, *) {
                ControlCenter.shared.reloadControls(ofKind: ExtensionProfile.controlKind)
            }
        #endif
        await closeSession()
    }

    private func closeSession(startError: Error? = nil) async {
        #if os(macOS)
            xpcService?.markServiceNotReady(startError ?? NSError(domain: "CommandXPC", code: -1, userInfo: [
                NSLocalizedDescriptionKey: "Command server stopped",
            ]))
            xpcListener?.invalidate()
            xpcListener = nil
            xpcService?.commandServer = nil
            xpcService = nil
        #endif
        let server = try? await runOnServiceQueue { [self] in
            serviceStopped = true
            stopService()
            #if os(macOS)
                locationManager = nil
                locationDelegate = nil
            #endif
            let server = commandServer
            commandServer = nil
            tunnelOptions = nil
            return server
        }
        if let server {
            if startError == nil {
                try? await Task.sleep(nanoseconds: 100 * NSEC_PER_MSEC)
            }
            server.close()
        }
        platformInterface = nil
    }

    override open func handleAppMessage(_ messageData: Data) async -> Data? {
        #if os(iOS) || os(tvOS)
            profileUpdater?.cancel()
            defer {
                profileUpdater?.check()
            }
        #endif
        do {
            let options = try ExtensionStartOptions.decode(messageData)
            try await runOnServiceQueue { [self] in
                try applyStartOptions(options)
                try persistStartOptions(options)
                try reloadServiceLocked()
            }
            return nil
        } catch {
            return error.localizedDescription.data(using: .utf8)
        }
    }

    override open func sleep() async {
        if let commandServer {
            commandServer.pause()
        }
    }

    override open func wake() {
        if let commandServer {
            commandServer.wake()
        }
        #if os(iOS) || os(tvOS)
            profileUpdater?.check()
        #endif
    }
}
