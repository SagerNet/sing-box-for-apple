#if os(macOS)
    import Foundation
    import Library
    import os
    import Perception
    import SystemExtensions

    private let logger = Logger(category: "SystemExtension")

    @MainActor
    @Perceptible
    public final class SystemExtension: NSObject, @preconcurrency OSSystemExtensionRequestDelegate {
        public static let shared = SystemExtension()

        enum Status {
            case checking, notInstalled, awaitingApproval, installed, needsReboot
        }

        enum Action {
            case install, update, uninstall, startup
        }

        private(set) var status: Status = .checking
        var alert: AlertState?
        var isBusy: Bool {
            operation != nil
        }

        private var operation: (action: Action, request: OSSystemExtensionRequest)?
        @PerceptionIgnored private var propertiesRequest: OSSystemExtensionRequest?
        @PerceptionIgnored private var retryCount = 0

        override private init() {}

        public func refresh() {
            guard !isBusy, propertiesRequest == nil, status != .needsReboot else { return }
            let request = OSSystemExtensionRequest.propertiesRequest(forExtensionWithIdentifier: AppConfiguration.systemExtensionBundleID, queue: .main)
            propertiesRequest = request
            request.delegate = self
            OSSystemExtensionManager.shared.submitRequest(request)
        }

        public func request(_ request: OSSystemExtensionRequest, foundProperties properties: [OSSystemExtensionProperties]) {
            guard request === propertiesRequest else { return }
            propertiesRequest = nil
            retryCount = 0
            let initial = status == .checking
            let extensions = properties.filter { !$0.isUninstalling }
            if extensions.isEmpty {
                status = .notInstalled
            } else if extensions.contains(where: \.isAwaitingUserApproval) || !extensions.contains(where: \.isEnabled) {
                status = .awaitingApproval
            } else {
                status = .installed
                if initial {
                    perform(.startup)
                }
            }
        }

        func perform(_ action: Action) {
            guard !isBusy else { return }
            propertiesRequest = nil
            retryCount = 0
            let request: OSSystemExtensionRequest
            if action == .uninstall {
                request = .deactivationRequest(forExtensionWithIdentifier: AppConfiguration.systemExtensionBundleID, queue: .main)
            } else {
                request = .activationRequest(forExtensionWithIdentifier: AppConfiguration.systemExtensionBundleID, queue: .main)
            }
            operation = (action, request)
            request.delegate = self
            Task {
                if action == .install {
                    await SharedPreferences.rootHelperPromptPending.set(true)
                }
                OSSystemExtensionManager.shared.submitRequest(request)
            }
        }

        public func request(_: OSSystemExtensionRequest, actionForReplacingExtension existing: OSSystemExtensionProperties, withExtension ext: OSSystemExtensionProperties) -> OSSystemExtensionRequest.ReplacementAction {
            if operation?.action == .update || existing.isAwaitingUserApproval {
                return .replace
            }
            if existing.bundleIdentifier == ext.bundleIdentifier,
               existing.bundleVersion == ext.bundleVersion,
               existing.bundleShortVersion == ext.bundleShortVersion
            {
                return .cancel
            }
            return .replace
        }

        public func requestNeedsUserApproval(_ request: OSSystemExtensionRequest) {
            guard request === operation?.request else { return }
            status = .awaitingApproval
        }

        public func request(_ request: OSSystemExtensionRequest, didFinishWithResult result: OSSystemExtensionRequest.Result) {
            guard let operation, request === operation.request else { return }
            self.operation = nil
            if result == .willCompleteAfterReboot {
                status = operation.action == .install ? .needsReboot : .installed
                alert = AlertState(title: String(localized: "System Extension"), message: String(localized: "Reboot required."))
                return
            }
            switch operation.action {
            case .install, .startup, .update:
                status = .installed
                UserServiceEndpointPublisher.shared.refreshEndpointRegistration()
                if operation.action == .update {
                    alert = AlertState(title: String(localized: "Update"), message: String(localized: "System Extension updated."))
                }
            case .uninstall:
                status = .notInstalled
                alert = AlertState(title: String(localized: "Uninstall"), message: String(localized: "System Extension removed."))
            }
        }

        public func request(_ request: OSSystemExtensionRequest, didFailWithError error: Error) {
            if request === propertiesRequest {
                if retryCount < 2 {
                    retryCount += 1
                    Task {
                        try? await Task.sleep(for: .seconds(1))
                        guard propertiesRequest === request else { return }
                        propertiesRequest = nil
                        refresh()
                    }
                    return
                }
                propertiesRequest = nil
                retryCount = 0
                logger.error("get system extension properties: \(error)")
                if status == .checking {
                    status = .notInstalled
                }
                return
            }
            guard let operation, request === operation.request else { return }
            self.operation = nil
            status = operation.action == .install ? .notInstalled : .installed
            switch operation.action {
            case .startup:
                logger.error("setup system extension error: \(error)")
            case .install:
                Task { await SharedPreferences.rootHelperPromptPending.set(false) }
                alert = AlertState(action: "install system extension", error: error)
            case .update:
                alert = AlertState(action: "update system extension", error: error)
            case .uninstall:
                alert = AlertState(action: "uninstall system extension", error: error)
            }
            refresh()
        }
    }
#endif
