import Foundation
import Libbox
import Library
import Perception
import SwiftUI

public struct USBInterfaceData: Identifiable {
    public let id: Int
    public let interfaceClass: Int32
    public let interfaceSubClass: Int32
    public let interfaceProtocol: Int32
}

public struct USBSharedDeviceData: Identifiable {
    public let id: String
    public let busID: String
    public let stableID: String
    public let backend: Int32
    public let state: Int32
    public let deviceID: String
    public let busNum: Int32
    public let devNum: Int32
    public let speed: Int32
    public let vendorID: Int32
    public let productID: Int32
    public let bcdDevice: Int32
    public let deviceClass: Int32
    public let deviceSubClass: Int32
    public let deviceProtocol: Int32
    public let configurationValue: Int32
    public let numConfigurations: Int32
    public let serial: String
    public let product: String
    public let interfaces: [USBInterfaceData]

    public var displayName: String {
        if !product.isEmpty {
            return product
        }
        if vendorID != 0 || productID != 0 {
            return usbFormatVidPid(vendorID, productID)
        }
        return busID
    }
}

public struct USBIPServerData: Identifiable {
    public let id: String
    public let serverTag: String
    public let readOnly: Bool
    public let devices: [USBSharedDeviceData]
}

@MainActor
@Perceptible
public final class USBIPStatusViewModel: BaseViewModel {
    public var servers: [USBIPServerData] = []
    public var isSubscribed = false

    private static let minAPIVersionUSBIP: Int32 = 2

    @PerceptionIgnored private var statusSubscription: USBIPServerStatusSubscription?

    public func subscribe() {
        guard !isSubscribed else { return }
        isSubscribed = true

        let handler = StatusHandler(self)
        Task { [weak self] in
            do {
                let subscription = try await Task.detached { () -> USBIPServerStatusSubscription? in
                    let client = try CommandTarget.standaloneClient()
                    let apiVersion = try client.getAPIVersion()
                    guard apiVersion >= Self.minAPIVersionUSBIP else { return nil }
                    return try client.subscribeUSBIPServerStatus(handler)
                }.value
                guard let self, self.isSubscribed else {
                    try? subscription?.close()
                    return
                }
                guard let subscription else {
                    self.isSubscribed = false
                    self.servers = []
                    return
                }
                self.statusSubscription = subscription
            } catch {
                guard let self else { return }
                self.isSubscribed = false
                self.servers = []
            }
        }
    }

    deinit {
        try? statusSubscription?.close()
    }

    public func cancel() {
        try? statusSubscription?.close()
        statusSubscription = nil
        isSubscribed = false
        servers = []
    }

    public func server(tag: String) -> USBIPServerData? {
        servers.first { $0.serverTag == tag }
    }

    private final class StatusHandler: USBIPServerStatusHandler, @unchecked Sendable {
        private weak var viewModel: USBIPStatusViewModel?

        init(_ viewModel: USBIPStatusViewModel?) {
            self.viewModel = viewModel
        }

        func onStatusUpdate(_ status: USBIPServerStatusUpdate) {
            let servers = Self.convertUpdate(status)
            DispatchQueue.main.async { [self] in
                guard let viewModel, viewModel.isSubscribed else { return }
                viewModel.servers = servers
            }
        }

        /// A remote server without a usbip-server (or an older server) ends the stream silently,
        /// matching the daemon's NotFound/Unavailable handling. Clear state without an alert so the
        /// Services section just stays hidden instead of nagging the user.
        func onError(_: String) {
            DispatchQueue.main.async { [self] in
                guard let viewModel, viewModel.isSubscribed else { return }
                viewModel.isSubscribed = false
                viewModel.statusSubscription = nil
                viewModel.servers = []
            }
        }

        private static func convertUpdate(_ status: USBIPServerStatusUpdate) -> [USBIPServerData] {
            status.servers.map(convertServer)
        }

        private static func convertServer(_ server: USBIPServerStatus) -> USBIPServerData {
            USBIPServerData(
                id: server.serverTag,
                serverTag: server.serverTag,
                readOnly: server.readOnly,
                devices: server.devices.map(convertDevice)
            )
        }

        private static func convertDevice(_ device: USBSharedDevice) -> USBSharedDeviceData {
            let interfaces = device.interfaces.toInterfaceDataArray()
            return USBSharedDeviceData(
                id: device.stableID.isEmpty ? device.busID : device.stableID,
                busID: device.busID,
                stableID: device.stableID,
                backend: device.backend,
                state: device.state,
                deviceID: device.deviceID,
                busNum: device.busNum,
                devNum: device.devNum,
                speed: device.speed,
                vendorID: device.vendorID,
                productID: device.productID,
                bcdDevice: device.bcdDevice,
                deviceClass: device.deviceClass,
                deviceSubClass: device.deviceSubClass,
                deviceProtocol: device.deviceProtocol,
                configurationValue: device.configurationValue,
                numConfigurations: device.numConfigurations,
                serial: device.serial,
                product: device.product,
                interfaces: interfaces
            )
        }
    }
}
