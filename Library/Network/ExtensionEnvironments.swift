import Combine
import Foundation
import Perception
import SwiftUI
#if canImport(UIKit)
    import UIKit
#elseif canImport(AppKit)
    import AppKit
#endif

public struct AlertState: Equatable {
    public var title: String
    public var message: String
    public var primaryButton: ButtonState?
    public var secondaryButton: ButtonState?
    public var onDismiss: (() -> Void)?

    public struct ButtonState: Equatable {
        public var label: String
        public var role: ButtonRole?
        public var action: (() -> Void)?

        public init(label: String, role: ButtonRole? = nil, action: (() -> Void)? = nil) {
            self.label = label
            self.role = role
            self.action = action
        }

        public static func == (lhs: ButtonState, rhs: ButtonState) -> Bool {
            lhs.label == rhs.label && lhs.role == rhs.role
        }

        public static func `default`(_ label: String, action: (() -> Void)? = nil) -> ButtonState {
            ButtonState(label: label, action: action)
        }

        public static func cancel(_ label: String = String(localized: "Cancel"), action: (() -> Void)? = nil) -> ButtonState {
            ButtonState(label: label, role: .cancel, action: action)
        }

        public static func destructive(_ label: String, action: (() -> Void)? = nil) -> ButtonState {
            ButtonState(label: label, role: .destructive, action: action)
        }
    }

    private static func formatErrorMessage(action: String, error: Error) -> String {
        let normalizedAction = action.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedDescription = error.localizedDescription.trimmingCharacters(in: .whitespacesAndNewlines)
        let actionText = normalizedAction.isEmpty ? "complete operation" : normalizedAction
        if normalizedDescription.isEmpty {
            return "Failed to \(actionText)"
        }
        return "Failed to \(actionText)\n\(normalizedDescription)"
    }

    private static func copyErrorMessage(_ text: String) {
        #if canImport(UIKit) && !os(tvOS)
            UIPasteboard.general.string = text
        #elseif canImport(AppKit)
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
        #endif
    }

    private static var supportsErrorCopy: Bool {
        #if canImport(UIKit) && !os(tvOS)
            true
        #elseif canImport(AppKit)
            true
        #else
            false
        #endif
    }

    public init(action: String, error: Error, dismiss: (() -> Void)? = nil) {
        let errorMessage = Self.formatErrorMessage(action: action, error: error)
        self.init(errorMessage: errorMessage, dismiss: dismiss)
        if Self.supportsErrorCopy {
            primaryButton = .default(String(localized: "Copy")) {
                Self.copyErrorMessage(errorMessage)
            }
            secondaryButton = .default(String(localized: "Ok"), action: dismiss)
        }
    }

    public init(errorMessage: String, dismiss: (() -> Void)? = nil) {
        title = String(localized: "Error")
        message = errorMessage
        if Self.supportsErrorCopy {
            primaryButton = .default(String(localized: "Copy")) {
                Self.copyErrorMessage(errorMessage)
            }
            secondaryButton = .default(String(localized: "Ok"), action: dismiss)
        } else {
            primaryButton = .default(String(localized: "Ok"), action: dismiss)
            secondaryButton = nil
        }
        onDismiss = nil
    }

    public init(title: String, message: String, dismissButton: ButtonState? = nil) {
        self.title = title
        self.message = message
        primaryButton = dismissButton ?? .default(String(localized: "Ok"))
        secondaryButton = nil
        onDismiss = nil
    }

    public init(title: String, message: String, primaryButton: ButtonState, secondaryButton: ButtonState) {
        self.title = title
        self.message = message
        self.primaryButton = primaryButton
        self.secondaryButton = secondaryButton
        onDismiss = nil
    }

    public init(title: String, message: String, primaryButton: ButtonState, secondaryButton: ButtonState, onDismiss: @escaping () -> Void) {
        self.title = title
        self.message = message
        self.primaryButton = primaryButton
        self.secondaryButton = secondaryButton
        self.onDismiss = onDismiss
    }

    public static func == (lhs: AlertState, rhs: AlertState) -> Bool {
        lhs.title == rhs.title && lhs.message == rhs.message &&
            lhs.primaryButton == rhs.primaryButton && lhs.secondaryButton == rhs.secondaryButton
    }
}

public extension View {
    func alert(_ binding: Binding<AlertState?>) -> some View {
        alert(
            binding.wrappedValue?.title ?? "",
            isPresented: Binding(
                get: { binding.wrappedValue != nil },
                set: { newValue, _ in
                    if !newValue {
                        binding.wrappedValue?.onDismiss?()
                        binding.wrappedValue = nil
                    }
                }
            ),
            presenting: binding.wrappedValue
        ) { alertState in
            if let secondary = alertState.secondaryButton {
                Button(role: alertState.primaryButton?.role) {
                    alertState.primaryButton?.action?()
                } label: {
                    Text(alertState.primaryButton?.label ?? "Ok")
                }
                Button(role: secondary.role) {
                    secondary.action?()
                } label: {
                    Text(secondary.label)
                }
            } else if let primary = alertState.primaryButton {
                Button(role: primary.role) {
                    primary.action?()
                } label: {
                    Text(primary.label)
                }
            }
        } message: { alertState in
            Text(alertState.message)
        }
    }
}

public struct ImportRemoteProfileRequest: Hashable, Identifiable {
    public var id: String {
        url
    }

    public let name: String
    public let url: String

    public init(name: String, url: String) {
        self.name = name
        self.url = url
    }
}

@MainActor
@Perceptible
public class ExtensionEnvironments {
    public let commandClient = CommandClient([.log, .status, .groups, .clashMode])
    public let crashReportManager = CrashReportManager()
    public let oomReportManager = OOMReportManager()
    public let powerReportManager = PowerReportManager()
    public var totalUnreadReportCount: Int {
        crashReportManager.unreadCount + oomReportManager.unreadCount + powerReportManager.unreadCount
    }

    public var taildropUnreadCount = 0
    public var pendingTaildropEndpointTag: String?
    public var toolsBadgeCount: Int {
        totalUnreadReportCount + taildropUnreadCount
    }

    public var extensionProfileLoading = true
    public var extensionProfile: ExtensionProfile?
    public var emptyProfiles = false
    public var pendingImportRemoteProfile: ImportRemoteProfileRequest?
    public var remoteServer: RemoteServer?
    /// Set when a remote control session fails: the session is already torn down
    /// (back to local device), and the UI should surface this alert once.
    public var remoteControlAlert: AlertState?
    @PerceptionIgnored private var remoteSessionHadConnected = false

    @PerceptionIgnored public var logSearchText = ""
    @PerceptionIgnored public var connectionSearchText = ""

    public let profileUpdate = PassthroughSubject<Void, Never>()
    public let selectedProfileUpdate = PassthroughSubject<Void, Never>()
    public let openSettings = PassthroughSubject<Void, Never>()
    @PerceptionIgnored private var commandClientEvents: AnyCancellable?

    public init() {
        commandClientEvents = commandClient.events.sink { [weak self] event in
            guard let self else { return }
            switch event {
            case .connected:
                if remoteServer != nil {
                    remoteSessionHadConnected = true
                }
            case let .error(message):
                handleRemoteControlError(message)
            }
        }
        if Variant.screenshotMode {
            extensionProfileLoading = false
            extensionProfile = .mock
            commandClient.setupMockData()
        }
    }

    public func postReload() {
        Task {
            await restoreRemoteControl()
            await reload()
            await crashReportManager.refresh()
            await oomReportManager.refresh()
            await powerReportManager.refresh()
        }
    }

    @PerceptionIgnored private var remoteControlRestored = false
    private func restoreRemoteControl() async {
        // Remote control is not available on tvOS.
        #if !os(tvOS)
            if Variant.screenshotMode {
                return
            }
            guard !remoteControlRestored else { return }
            remoteControlRestored = true
            let serverID = await SharedPreferences.activeRemoteServerID.get()
            guard serverID != 0, remoteServer == nil else { return }
            guard let server = try? await RemoteServerManager.get(serverID) else {
                await SharedPreferences.activeRemoteServerID.set(0)
                return
            }
            enterRemoteControl(server)
        #endif
    }

    public func reload() async {
        if Variant.screenshotMode {
            return
        }
        if let newProfile = try? await ExtensionProfile.load() {
            if extensionProfile == nil || extensionProfile?.status == .invalid {
                newProfile.register()
                extensionProfile = newProfile
                extensionProfileLoading = false
            }
        } else {
            extensionProfile = nil
            extensionProfileLoading = false
        }
    }

    /// Whether a service daemon (local extension or remote server) is available
    /// for command client calls.
    public var serviceAvailable: Bool {
        if remoteServer != nil {
            return true
        }
        return extensionProfile?.status.isConnectedStrict == true
    }

    public func connect() {
        if Variant.screenshotMode {
            return
        }
        if remoteServer != nil {
            if !commandClient.isConnected {
                commandClient.connect()
            }
            return
        }
        guard let profile = extensionProfile else {
            return
        }
        if profile.status.isConnected, !commandClient.isConnected {
            commandClient.connect()
        }
    }

    public func enterRemoteControl(_ server: RemoteServer) {
        CommandTarget.setRemoteServer(server)
        remoteServer = server
        remoteSessionHadConnected = false
        commandClient.disconnect()
        commandClient.connect()
        Task {
            await SharedPreferences.activeRemoteServerID.set(server.mustID)
        }
    }

    public func exitRemoteControl() {
        guard remoteServer != nil else {
            return
        }
        CommandTarget.setRemoteServer(nil)
        remoteServer = nil
        remoteSessionHadConnected = false
        commandClient.disconnect()
        connect()
        Task {
            await SharedPreferences.activeRemoteServerID.set(0)
        }
    }

    private func handleRemoteControlError(_ message: String) {
        guard let server = remoteServer else {
            return
        }
        let description = remoteSessionHadConnected
            ? "Disconnected from remote server \(server.displayName)"
            : "Failed to connect to remote server \(server.displayName)"
        exitRemoteControl()
        remoteControlAlert = AlertState(errorMessage: "\(description)\n\(message)")
    }
}
