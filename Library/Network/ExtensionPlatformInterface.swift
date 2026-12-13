import Foundation
import Libbox
import NetworkExtension
import os
import UserNotifications
#if os(macOS)
    import CoreWLAN
#endif
#if os(iOS) || os(tvOS)
    import DeviceKit
#endif

public final class ExtensionPlatformInterface: PlatformInterface, CommandServerHandler, @unchecked Sendable {
    private static let logger = Logger(category: "ExtensionPlatformInterface")
    private let tunnel: ExtensionProvider
    private var networkSettings: NEPacketTunnelNetworkSettings?

    init(_ tunnel: ExtensionProvider) {
        self.tunnel = tunnel
    }

    public func openTun(_ options: TunOptionsRef?) throws -> Int32 {
        try runBlocking { [self] in
            try await openTun0(options)
        }
    }

    private func openTun0(_ options: TunOptionsRef?) async throws -> Int32 {
        guard let options else {
            throw NSError(domain: "ExtensionPlatformInterface", code: 0, userInfo: [NSLocalizedDescriptionKey: String(localized: "Nil options")])
        }

        let prefs = tunnel.overridePreferences ?? ExtensionProvider.OverridePreferences()
        let autoRouteUseSubRangesByDefault = prefs.autoRouteUseSubRangesByDefault
        let excludeAPNsRoute = prefs.excludeAPNsRoute
        let excludeDefaultRoute = prefs.excludeDefaultRoute
        let systemProxyEnabled = prefs.systemProxyEnabled

        let settings = NEPacketTunnelNetworkSettings(tunnelRemoteAddress: "127.0.0.1")
        settings.mtu = NSNumber(value: options.getMTU())

        let ipv4AddressPrefixes = options.getInet4Address()
        let ipv4Address = ipv4AddressPrefixes.map(\.address)
        let ipv4Mask = ipv4AddressPrefixes.map(\.mask)

        let ipv6AddressPrefixes = options.getInet6Address()
        let ipv6Address = ipv6AddressPrefixes.map(\.address)
        let ipv6Prefixes = ipv6AddressPrefixes.map { NSNumber(value: $0.prefix) }

        if options.getAutoRoute() {
            var dnsSettings: NEDNSSettings?
            if options.getDNSMode() != DNSModeDisabled {
                let dnsServers = try options.getDNSServerAddress()
                if !dnsServers.isEmpty {
                    dnsSettings = NEDNSSettings(servers: dnsServers)
                }
            }

            let ipv4Settings = NEIPv4Settings(addresses: ipv4Address, subnetMasks: ipv4Mask)
            var ipv4Routes: [NEIPv4Route] = []
            var ipv4ExcludeRoutes: [NEIPv4Route] = []

            let inet4RouteAddresses = options.getInet4RouteAddress()
            if !inet4RouteAddresses.isEmpty {
                for ipv4RoutePrefix in inet4RouteAddresses {
                    ipv4Routes.append(NEIPv4Route(destinationAddress: ipv4RoutePrefix.address, subnetMask: ipv4RoutePrefix.mask))
                }
            } else if autoRouteUseSubRangesByDefault {
                ipv4Routes.append(NEIPv4Route(destinationAddress: "1.0.0.0", subnetMask: "255.0.0.0"))
                ipv4Routes.append(NEIPv4Route(destinationAddress: "2.0.0.0", subnetMask: "254.0.0.0"))
                ipv4Routes.append(NEIPv4Route(destinationAddress: "4.0.0.0", subnetMask: "252.0.0.0"))
                ipv4Routes.append(NEIPv4Route(destinationAddress: "8.0.0.0", subnetMask: "248.0.0.0"))
                ipv4Routes.append(NEIPv4Route(destinationAddress: "16.0.0.0", subnetMask: "240.0.0.0"))
                ipv4Routes.append(NEIPv4Route(destinationAddress: "32.0.0.0", subnetMask: "224.0.0.0"))
                ipv4Routes.append(NEIPv4Route(destinationAddress: "64.0.0.0", subnetMask: "192.0.0.0"))
                ipv4Routes.append(NEIPv4Route(destinationAddress: "128.0.0.0", subnetMask: "128.0.0.0"))
            } else {
                ipv4Routes.append(NEIPv4Route.default())
            }

            for ipv4RoutePrefix in options.getInet4RouteExcludeAddress() {
                ipv4ExcludeRoutes.append(NEIPv4Route(destinationAddress: ipv4RoutePrefix.address, subnetMask: ipv4RoutePrefix.mask))
            }
            if excludeDefaultRoute, !ipv4Routes.isEmpty {
                if !ipv4ExcludeRoutes.contains(where: { it in
                    it.destinationAddress == "0.0.0.0" && it.destinationSubnetMask == "255.255.255.254"
                }) {
                    ipv4ExcludeRoutes.append(NEIPv4Route(destinationAddress: "0.0.0.0", subnetMask: "255.255.255.254"))
                }
            }
            let hasDefaultRoute = ipv4Routes.contains(where: {
                $0.destinationAddress == "0.0.0.0" && $0.destinationSubnetMask == "0.0.0.0"
            })
            let apnsRoute = NEIPv4Route(destinationAddress: "17.0.0.0", subnetMask: "255.0.0.0")
            func isAPNsRoute(_ route: NEIPv4Route) -> Bool {
                route.destinationAddress == apnsRoute.destinationAddress && route.destinationSubnetMask == apnsRoute.destinationSubnetMask
            }
            if excludeAPNsRoute, !ipv4Routes.isEmpty, !ipv4ExcludeRoutes.contains(where: isAPNsRoute) {
                ipv4ExcludeRoutes.append(apnsRoute)
            }
            #if os(iOS)
                // On iOS 27.3, APNs can miss the tunnel with only the default route.
                if #available(iOS 27.3, *), hasDefaultRoute, !ipv4Address.isEmpty,
                   tunnel.protocolConfiguration.includeAllNetworks, !tunnel.protocolConfiguration.excludeAPNs,
                   !ipv4Routes.contains(where: isAPNsRoute)
                {
                    let excluded = ipv4ExcludeRoutes.contains { route in
                        let mask = inet_addr(route.destinationSubnetMask) & inet_addr(apnsRoute.destinationSubnetMask)
                        return inet_addr(route.destinationAddress) & mask == inet_addr(apnsRoute.destinationAddress) & mask
                    }
                    if !excluded {
                        ipv4Routes.append(apnsRoute)
                    }
                }
            #endif

            ipv4Settings.includedRoutes = ipv4Routes
            ipv4Settings.excludedRoutes = ipv4ExcludeRoutes
            settings.ipv4Settings = ipv4Settings

            let ipv6Settings = NEIPv6Settings(addresses: ipv6Address, networkPrefixLengths: ipv6Prefixes)
            var ipv6Routes: [NEIPv6Route] = []
            var ipv6ExcludeRoutes: [NEIPv6Route] = []

            let inet6RouteAddresses = options.getInet6RouteAddress()
            if !inet6RouteAddresses.isEmpty {
                for ipv6RoutePrefix in inet6RouteAddresses {
                    ipv6Routes.append(NEIPv6Route(destinationAddress: ipv6RoutePrefix.address, networkPrefixLength: NSNumber(value: ipv6RoutePrefix.prefix)))
                }
            } else if autoRouteUseSubRangesByDefault {
                ipv6Routes.append(NEIPv6Route(destinationAddress: "100::", networkPrefixLength: 8))
                ipv6Routes.append(NEIPv6Route(destinationAddress: "200::", networkPrefixLength: 7))
                ipv6Routes.append(NEIPv6Route(destinationAddress: "400::", networkPrefixLength: 6))
                ipv6Routes.append(NEIPv6Route(destinationAddress: "800::", networkPrefixLength: 5))
                ipv6Routes.append(NEIPv6Route(destinationAddress: "1000::", networkPrefixLength: 4))
                ipv6Routes.append(NEIPv6Route(destinationAddress: "2000::", networkPrefixLength: 3))
                ipv6Routes.append(NEIPv6Route(destinationAddress: "4000::", networkPrefixLength: 2))
                ipv6Routes.append(NEIPv6Route(destinationAddress: "8000::", networkPrefixLength: 1))
            } else {
                ipv6Routes.append(NEIPv6Route.default())
            }

            for ipv6RoutePrefix in options.getInet6RouteExcludeAddress() {
                ipv6ExcludeRoutes.append(NEIPv6Route(destinationAddress: ipv6RoutePrefix.address, networkPrefixLength: NSNumber(value: ipv6RoutePrefix.prefix)))
            }

            if excludeDefaultRoute, !ipv6Routes.isEmpty {
                if !ipv6ExcludeRoutes.contains(where: { it in
                    it.destinationAddress == "::" && it.destinationNetworkPrefixLength == 127
                }) {
                    ipv6ExcludeRoutes.append(NEIPv6Route(destinationAddress: "::", networkPrefixLength: 127))
                }
            }

            ipv6Settings.includedRoutes = ipv6Routes
            ipv6Settings.excludedRoutes = ipv6ExcludeRoutes
            settings.ipv6Settings = ipv6Settings

            if !hasDefaultRoute {
                dnsSettings?.matchDomains = [""]
                dnsSettings?.matchDomainsNoSearch = true
            }
            settings.dnsSettings = dnsSettings
        } else {
            if !ipv4Address.isEmpty {
                let ipv4Settings = NEIPv4Settings(addresses: ipv4Address, subnetMasks: ipv4Mask)
                var ipv4Routes: [NEIPv4Route] = []
                for ipv4Prefix in ipv4AddressPrefixes where ipv4Prefix.prefix < 32 {
                    var address = in_addr()
                    var mask = in_addr()
                    if inet_pton(AF_INET, ipv4Prefix.address, &address) == 1,
                       inet_pton(AF_INET, ipv4Prefix.mask, &mask) == 1
                    {
                        var maskedAddress = in_addr(s_addr: address.s_addr & mask.s_addr)
                        withUnsafeTemporaryAllocation(of: CChar.self, capacity: Int(INET_ADDRSTRLEN)) { buffer in
                            if let baseAddress = buffer.baseAddress,
                               inet_ntop(AF_INET, &maskedAddress, baseAddress, socklen_t(INET_ADDRSTRLEN)) != nil
                            {
                                ipv4Routes.append(NEIPv4Route(destinationAddress: String(cString: baseAddress), subnetMask: ipv4Prefix.mask))
                            }
                        }
                    }
                }
                ipv4Settings.includedRoutes = ipv4Routes
                settings.ipv4Settings = ipv4Settings
            }
            if !ipv6Address.isEmpty {
                settings.ipv6Settings = NEIPv6Settings(addresses: ipv6Address, networkPrefixLengths: ipv6Prefixes)
            }
        }

        if options.isHTTPProxyEnabled() {
            let proxySettings = NEProxySettings()
            let proxyServer = NEProxyServer(address: options.getHTTPProxyServer(), port: Int(options.getHTTPProxyServerPort()))
            proxySettings.httpServer = proxyServer
            proxySettings.httpsServer = proxyServer
            if systemProxyEnabled {
                proxySettings.httpEnabled = true
                proxySettings.httpsEnabled = true
            }
            var bypassDomains = options.getHTTPProxyBypassDomain()
            if excludeAPNsRoute {
                if !bypassDomains.contains(where: { it in
                    it == "push.apple.com"
                }) {
                    bypassDomains.append("push.apple.com")
                }
            }
            if !bypassDomains.isEmpty {
                proxySettings.exceptionList = bypassDomains
            }
            let matchDomains = options.getHTTPProxyMatchDomain()
            if !matchDomains.isEmpty {
                proxySettings.matchDomains = matchDomains
            }
            settings.proxySettings = proxySettings
        }

        networkSettings = settings
        try await tunnel.setTunnelNetworkSettings(settings)

        if let tunFd = tunnel.packetFlow.value(forKeyPath: "socket.fileDescriptor") as? Int32 {
            return tunFd
        }

        let tunFdFromLoop = getTunnelFileDescriptor()
        if tunFdFromLoop != -1 {
            return tunFdFromLoop
        } else {
            throw NSError(domain: "ExtensionPlatformInterface", code: 0, userInfo: [NSLocalizedDescriptionKey: String(localized: "Missing file descriptor")])
        }
    }

    public func usePlatformAutoDetectInterfaceControl() -> Bool {
        false
    }

    public func autoDetectInterfaceControl(_: Int32) throws {}

    public func findConnectionOwner(_ ipProtocol: Int32, _ sourceAddress: String, _ sourcePort: Int32, _ destinationAddress: String, _ destinationPort: Int32) throws -> ConnectionOwner? {
        #if os(macOS)
            if Variant.useSystemExtension {
                let owner = try RootHelperClient.shared.findConnectionOwner(
                    ipProtocol: ipProtocol,
                    sourceAddress: sourceAddress,
                    sourcePort: sourcePort,
                    destinationAddress: destinationAddress,
                    destinationPort: destinationPort
                )
                let result = newConnectionOwner()
                result.userId = owner.userId
                result.userName = owner.userName
                result.processPaths = owner.processPaths
                return result
            }
        #elseif JAILBREAK
            let owner = try ShellHelperClient.shared.findConnectionOwner(
                ipProtocol: ipProtocol,
                sourceAddress: sourceAddress,
                sourcePort: sourcePort,
                destinationAddress: destinationAddress,
                destinationPort: destinationPort
            )
            let result = newConnectionOwner()
            result.userId = owner.userId
            result.userName = owner.userName
            result.processPaths = owner.processPaths
            return result
        #endif
        throw NSError(domain: "ExtensionPlatformInterface", code: 0, userInfo: [NSLocalizedDescriptionKey: String(localized: "Not implemented")])
    }

    public func writeLog(_ message: String?) {
        guard let message else {
            return
        }
        tunnel.writeMessage(message)
    }

    private var nwMonitor: NWPathMonitor?
    private var lastNetworkPath: String?

    public func startDefaultInterfaceMonitor(_ listener: InterfaceUpdateListenerRef?) throws {
        guard let listener else {
            return
        }
        let monitor = NWPathMonitor()
        nwMonitor = monitor
        let semaphore = DispatchSemaphore(value: 0)
        monitor.pathUpdateHandler = { path in
            self.onUpdateDefaultInterface(listener, path)
            semaphore.signal()
            monitor.pathUpdateHandler = { path in
                self.onUpdateDefaultInterface(listener, path)
            }
        }
        monitor.start(queue: DispatchQueue.global())
        semaphore.wait()
    }

    private func onUpdateDefaultInterface(_ listener: InterfaceUpdateListenerRef, _ path: Network.NWPath) {
        let networkPath = describeNetworkPath(path)
        listener.updateNetworkPath(networkPath)
        if networkPath == lastNetworkPath {
            return
        }
        lastNetworkPath = networkPath
        guard path.status != .unsatisfied,
              let defaultInterface = path.availableInterfaces.first
        else {
            listener.updateDefaultInterface("", -1, false, false)
            return
        }
        listener.updateDefaultInterface(defaultInterface.name, Int32(defaultInterface.index), path.isExpensive, path.isConstrained)
    }

    private func describeNetworkPath(_ path: Network.NWPath) -> String {
        var components: [String] = []
        switch path.status {
        case .satisfied:
            components.append("satisfied")
        case .unsatisfied:
            components.append("unsatisfied(\(path.unsatisfiedReason))")
        case .requiresConnection:
            components.append("requiresConnection")
        @unknown default:
            components.append("unknown")
        }
        if !path.availableInterfaces.isEmpty {
            components.append("interfaces=" + path.availableInterfaces.map { "\($0.name)#\($0.index)/\($0.type)" }.joined(separator: ","))
        }
        if !path.gateways.isEmpty {
            components.append("gateways=" + path.gateways.map { "\($0)" }.sorted().joined(separator: ","))
        }
        if path.supportsIPv4 {
            components.append("ipv4")
        }
        if path.supportsIPv6 {
            components.append("ipv6")
        }
        if path.supportsDNS {
            components.append("dns")
        }
        if path.isExpensive {
            components.append("expensive")
        }
        if path.isConstrained {
            components.append("constrained")
        }
        return components.joined(separator: " ")
    }

    public func closeDefaultInterfaceMonitor(_: InterfaceUpdateListenerRef?) throws {
        nwMonitor?.cancel()
        nwMonitor = nil
        lastNetworkPath = nil
    }

    public func getInterfaces() throws -> [NetworkInterface] {
        guard let nwMonitor else {
            throw NSError(domain: "ExtensionPlatformInterface", code: 0, userInfo: [NSLocalizedDescriptionKey: String(localized: "NWMonitor not started")])
        }
        let path = nwMonitor.currentPath
        if path.status == .unsatisfied {
            return []
        }
        return path.availableInterfaces.map { it in
            let type: Int32
            switch it.type {
            case .wifi:
                type = InterfaceTypeWIFI
            case .cellular:
                type = InterfaceTypeCellular
            case .wiredEthernet:
                type = InterfaceTypeEthernet
            default:
                type = InterfaceTypeOther
            }
            return NetworkInterface(
                index: Int32(it.index),
                mtu: 0,
                name: it.name,
                addresses: [],
                flags: 0,
                type: type,
                dnsServer: [],
                dnsSearchDomain: [],
                gateway: [],
                metered: false
            )
        }
    }

    public func underNetworkExtension() -> Bool {
        true
    }

    public func underAppStore() -> Bool {
        Variant.underAppStore
    }

    public func includeAllNetworks() -> Bool {
        #if os(tvOS)
            return false
        #else
            return tunnel.overridePreferences?.includeAllNetworks ?? false
        #endif
    }

    public func clearDNSCache() {
        guard let networkSettings else {
            return
        }
        runBlocking {
            self.tunnel.reasserting = true
            defer { self.tunnel.reasserting = false }
            await withCheckedContinuation { continuation in
                self.tunnel.setTunnelNetworkSettings(nil) { _ in
                    continuation.resume()
                }
            }
            await withCheckedContinuation { continuation in
                self.tunnel.setTunnelNetworkSettings(networkSettings) { _ in
                    continuation.resume()
                }
            }
        }
    }

    public func readWIFIState() -> WIFIState? {
        #if os(iOS)
            let network = runBlocking {
                await NEHotspotNetwork.fetchCurrent()
            }
            guard let network else {
                return nil
            }
            return newWIFIState(network.ssid, network.bssid)
        #elseif os(macOS)
            if Variant.useSystemExtension {
                return UserServiceClient.shared.readWIFIState()
            }
            guard let interface = CWWiFiClient.shared().interface() else {
                return nil
            }
            guard let ssid = interface.ssid() else {
                return nil
            }
            guard let bssid = interface.bssid() else {
                return nil
            }
            return newWIFIState(ssid, bssid)
        #else
            return nil
        #endif
    }

    public func readWIFISSID() -> String? {
        #if os(iOS)
            return runBlocking {
                await NEHotspotNetwork.fetchCurrent()?.ssid
            }
        #elseif os(macOS)
            return CWWiFiClient.shared().interface()?.ssid()
        #else
            return nil
        #endif
    }

    public func connectSSHAgent() throws -> Int32 {
        #if os(macOS)
            if Variant.useSystemExtension {
                guard let fd = UserServiceClient.shared.connectSSHAgent() else {
                    throw NSError(domain: "ExtensionPlatformInterface", code: -1, userInfo: [
                        NSLocalizedDescriptionKey: "Failed to connect to SSH agent",
                    ])
                }
                return fd
            }
        #endif
        throw NSError(domain: "ExtensionPlatformInterface", code: -1, userInfo: [
            NSLocalizedDescriptionKey: "SSH agent forwarding is not supported",
        ])
    }

    public func serviceStop() throws {
        tunnel.stopService()
    }

    public func serviceReload() throws {
        try runBlocking { [self] in
            try await tunnel.reloadService()
        }
    }

    public func getSystemProxyStatus() throws -> SystemProxyStatus? {
        let status = newSystemProxyStatus()
        guard let networkSettings else {
            return status
        }
        guard let proxySettings = networkSettings.proxySettings else {
            return status
        }
        if proxySettings.httpServer == nil {
            return status
        }
        status.available = true
        status.enabled = proxySettings.httpEnabled
        return status
    }

    public func setSystemProxyEnabled(_ isEnabled: Bool) throws {
        guard let networkSettings else {
            return
        }
        guard let proxySettings = networkSettings.proxySettings else {
            return
        }
        if proxySettings.httpServer == nil {
            return
        }
        if proxySettings.httpEnabled == isEnabled {
            return
        }
        proxySettings.httpEnabled = isEnabled
        proxySettings.httpsEnabled = isEnabled
        networkSettings.proxySettings = proxySettings
        try runBlocking {
            try await self.tunnel.setTunnelNetworkSettings(networkSettings)
        }
    }

    public func triggerNativeCrash() throws {
        DispatchQueue.global().asyncAfter(deadline: .now() + .milliseconds(200)) {
            fatalError("debug native crash")
        }
    }

    public func writeDebugMessage(_ message: String) {
        Self.logger.debug("\(message, privacy: .public)")
    }

    func reset() {
        networkSettings = nil
        nwMonitor?.cancel()
        nwMonitor = nil
        #if os(macOS)
            neighborCallbackListener?.invalidate()
            neighborCallbackListener = nil
            neighborCallbackHandler = nil
        #endif
    }

    public func sendNotification(_ notification: Libbox.Notification?) throws {
        #if !os(tvOS)
            guard let notification else {
                return
            }
            #if os(macOS)
                if Variant.useSystemExtension {
                    try UserServiceClient.shared.sendNotification(notification)
                    return
                }
            #endif
            let center = UNUserNotificationCenter.current()
            let content = UNMutableNotificationContent()

            content.title = notification.title
            content.subtitle = notification.subtitle
            content.body = notification.body
            if !notification.openURL.isEmpty {
                content.userInfo["OPEN_URL"] = notification.openURL
                content.categoryIdentifier = "OPEN_URL"
            }
            content.interruptionLevel = .active
            let request = UNNotificationRequest(identifier: notification.identifier, content: content, trigger: nil)
            try runBlocking {
                #if !JAILBREAK
                    try await center.requestAuthorization(options: [.alert])
                #endif
                try await center.add(request)
            }
        #endif
    }

    public func cancelNotification(_ identifier: String, _ typeID: Int32) throws {
        #if !os(tvOS)
            #if os(macOS)
                if Variant.useSystemExtension {
                    try UserServiceClient.shared.cancelNotification(identifier)
                    return
                }
            #endif
            let center = UNUserNotificationCenter.current()
            center.removePendingNotificationRequests(withIdentifiers: [identifier])
            center.removeDeliveredNotifications(withIdentifiers: [identifier])
        #endif
    }

    #if os(macOS)
        private var neighborCallbackListener: NSXPCListener?
        private var neighborCallbackHandler: NeighborCallbackHandler?
    #endif

    public func startNeighborMonitor(_ listener: NeighborUpdateListenerRef?) throws {
        #if os(macOS)
            guard let listener else { return }
            if Variant.useSystemExtension {
                let handler = NeighborCallbackHandler(listener)
                let xpcListener = NSXPCListener.anonymous()
                xpcListener.delegate = handler
                xpcListener.resume()
                try RootHelperClient.shared.startNeighborMonitor(
                    callbackEndpoint: xpcListener.endpoint
                )
                neighborCallbackListener = xpcListener
                neighborCallbackHandler = handler
                return
            }
        #endif
    }

    public func registerMyInterface(_ name: String) {
        #if os(macOS)
            guard !name.isEmpty else { return }
            if Variant.useSystemExtension {
                try? RootHelperClient.shared.registerMyInterface(name: name)
            }
        #endif
    }

    public func closeNeighborMonitor(_: NeighborUpdateListenerRef?) throws {
        #if os(macOS)
            if Variant.useSystemExtension {
                try? RootHelperClient.shared.closeNeighborMonitor()
                neighborCallbackListener?.invalidate()
                neighborCallbackListener = nil
                neighborCallbackHandler = nil
                return
            }
        #endif
    }

    public func localDNSTransport() -> (any LocalDNSTransport)? {
        nil
    }

    public func usePlatformShell() -> Bool {
        #if os(macOS)
            return Variant.useSystemExtension
        #elseif JAILBREAK
            return true
        #else
            return false
        #endif
    }

    public func checkPlatformShell() throws {
        #if os(macOS) || JAILBREAK
            _ = try ShellHelperClient.shared.getVersion()
        #else
            throw NSError(domain: "ExtensionPlatformInterface", code: -1, userInfo: [
                NSLocalizedDescriptionKey: "SSH server is not supported",
            ])
        #endif
    }

    public func openShellSession(_ user: PlatformUser?, _ command: String, _ environ: [String], _ term: String, _ rows: Int32, _ cols: Int32) throws -> (any ShellSession)? {
        #if os(macOS) || JAILBREAK
            guard let user else {
                throw NSError(domain: "ExtensionPlatformInterface", code: -1, userInfo: [
                    NSLocalizedDescriptionKey: "missing user",
                ])
            }

            let payload = PlatformUserPayload(
                username: user.username,
                uid: user.uid,
                gid: user.gid,
                homeDir: user.homeDir,
                shell: user.shell,
                groups: user.groups
            )

            let (fileHandle, handle) = try ShellHelperClient.shared.openShellSession(
                user: payload,
                command: command,
                environ: environ,
                term: term,
                rows: rows,
                cols: cols
            )

            return RootHelperShellSession(fileHandle: fileHandle, handle: handle)
        #else
            throw NSError(domain: "ExtensionPlatformInterface", code: -1, userInfo: [
                NSLocalizedDescriptionKey: "SSH server is not supported",
            ])
        #endif
    }

    public func readSystemSSHHostKey() throws -> String {
        #if os(macOS) || JAILBREAK
            return try ShellHelperClient.shared.readSystemSSHHostKey()
        #else
            throw NSError(domain: "ExtensionPlatformInterface", code: -1, userInfo: [
                NSLocalizedDescriptionKey: "not supported on this platform",
            ])
        #endif
    }

    public func lookupSFTPServer() throws -> String {
        #if JAILBREAK
            return JailbreakConfiguration.sftpServerPath
        #else
            throw NSError(domain: "ExtensionPlatformInterface", code: -1, userInfo: [
                NSLocalizedDescriptionKey: "lookupSFTPServer is not supported on Apple platforms",
            ])
        #endif
    }

    public func tailscaleHostname() -> String {
        #if os(iOS) || os(tvOS)
            return Device.current.safeDescription
        #else
            return ""
        #endif
    }

    public func usePlatformBridge() -> Bool {
        #if os(macOS)
            return Variant.useSystemExtension
        #elseif JAILBREAK
            return true
        #else
            return false
        #endif
    }

    public func createBridge(_ options: BridgeOptions?) throws -> (any BridgeSession)? {
        #if os(macOS) || JAILBREAK
            guard let options else {
                throw NSError(domain: "ExtensionPlatformInterface", code: -1, userInfo: [
                    NSLocalizedDescriptionKey: "createBridge: missing options",
                ])
            }
            let handshake = try ShellHelperClient.shared.createBridgeService(
                bridgeName: options.bridgeName,
                mtu: options.mtu,
                inet4Port: options.inet4Port,
                inet6Port: options.inet6Port,
                interfaceName: options.interface
            )
            let tunFd = dup(handshake.fileHandle.fileDescriptor)
            guard tunFd >= 0 else {
                let dupErrno = errno
                try? ShellHelperClient.shared.closeBridgeService(handle: handshake.handle)
                throw NSError(domain: "ExtensionPlatformInterface", code: Int(dupErrno), userInfo: [
                    NSLocalizedDescriptionKey: "dup bridge tun fd: \(String(cString: strerror(dupErrno)))",
                ])
            }
            try? handshake.fileHandle.close()
            return BridgeServiceSession(
                fileDescriptor: tunFd,
                name: handshake.name,
                inet6Active: handshake.inet6Active,
                handle: handshake.handle
            )
        #else
            throw NSError(domain: "ExtensionPlatformInterface", code: -1, userInfo: [
                NSLocalizedDescriptionKey: "bridge is not supported on this platform",
            ])
        #endif
    }

    public func usePlatformAutoRedirect() -> Bool {
        false
    }

    public func createAutoRedirect(_: Data, _: AutoRedirectHandlerRef?) throws -> (any AutoRedirectSession)? {
        throw NSError(domain: "ExtensionPlatformInterface", code: -1, userInfo: [
            NSLocalizedDescriptionKey: "auto redirect is not supported on Apple platforms",
        ])
    }

    #if os(macOS) || JAILBREAK
        private final class BridgeServiceSession: BridgeSession {
            private let tunFileDescriptor: Int32
            private let tunName: String
            private let tunInet6Active: Bool
            private let handle: String

            init(fileDescriptor: Int32, name: String, inet6Active: Bool, handle: String) {
                tunFileDescriptor = fileDescriptor
                tunName = name
                tunInet6Active = inet6Active
                self.handle = handle
            }

            func fileDescriptor() -> Int32 {
                tunFileDescriptor
            }

            func name() -> String {
                tunName
            }

            func inet6Active() -> Bool {
                tunInet6Active
            }

            func setEgress(_ interfaceName: String) throws {
                try ShellHelperClient.shared.setBridgeEgress(handle: handle, egress: interfaceName)
            }

            func close() throws {
                try? ShellHelperClient.shared.closeBridgeService(handle: handle)
                Darwin.close(tunFileDescriptor)
            }
        }
    #endif

    public func lookupUser(_ username: String) throws -> PlatformUser? {
        #if os(macOS) || JAILBREAK
            guard let pw = getpwnam(username) else {
                throw NSError(domain: "ExtensionPlatformInterface", code: -1, userInfo: [
                    NSLocalizedDescriptionKey: "user not found: \(username)",
                ])
            }
            let result = newPlatformUser()
            result.username = String(cString: pw.pointee.pw_name)
            result.uid = Int32(pw.pointee.pw_uid)
            result.gid = Int32(pw.pointee.pw_gid)
            result.homeDir = String(cString: pw.pointee.pw_dir)
            if let shellPtr = pw.pointee.pw_shell {
                result.shell = String(cString: shellPtr)
            }

            var ngroups: Int32 = 64
            var groupIDs = [Int32](repeating: 0, count: Int(ngroups))
            var rc = groupIDs.withUnsafeMutableBufferPointer { buffer in
                getgrouplist(username, Int32(bitPattern: pw.pointee.pw_gid), buffer.baseAddress, &ngroups)
            }
            if rc == -1 {
                groupIDs = [Int32](repeating: 0, count: Int(ngroups))
                rc = groupIDs.withUnsafeMutableBufferPointer { buffer in
                    getgrouplist(username, Int32(bitPattern: pw.pointee.pw_gid), buffer.baseAddress, &ngroups)
                }
            }
            if rc == -1 {
                throw NSError(domain: "ExtensionPlatformInterface", code: -1, userInfo: [
                    NSLocalizedDescriptionKey: "getgrouplist failed for \(username)",
                ])
            }
            result.groups = Array(groupIDs.prefix(Int(ngroups)))
            return result
        #else
            throw NSError(domain: "ExtensionPlatformInterface", code: -1, userInfo: [
                NSLocalizedDescriptionKey: "SSH server is not supported",
            ])
        #endif
    }
}

#if os(macOS)
    private class NeighborCallbackHandler: NSObject, NSXPCListenerDelegate, NeighborTableListenerProtocol {
        private let listener: NeighborUpdateListenerRef

        init(_ listener: NeighborUpdateListenerRef) {
            self.listener = listener
        }

        func listener(_: NSXPCListener, shouldAcceptNewConnection newConnection: NSXPCConnection) -> Bool {
            let exportedInterface = NSXPCInterface(with: NeighborTableListenerProtocol.self)
            RootHelperXPC.configureListenerInterface(exportedInterface)
            newConnection.exportedInterface = exportedInterface
            newConnection.exportedObject = self
            newConnection.resume()
            return true
        }

        func updateNeighborTable(entries: NSArray) {
            let neighborEntries = entries.compactMap { ($0 as? NeighborEntryResult).map {
                NeighborEntry(address: $0.address, macAddress: $0.macAddress, hostname: $0.hostname)
            } }
            listener.updateNeighborTable(neighborEntries)
        }
    }
#endif
