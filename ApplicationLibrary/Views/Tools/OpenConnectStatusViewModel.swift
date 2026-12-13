import Foundation
import Libbox
import Library
import Perception
import SwiftUI

private enum OpenConnectBridgeError: LocalizedError {
    case createFormValues
    case createFormResponse
    case createBrowserResult
    case createBrowserResponse

    var errorDescription: String? {
        switch self {
        case .createFormValues:
            "Could not create the OpenConnect form values."
        case .createFormResponse:
            "Could not create the OpenConnect form response."
        case .createBrowserResult:
            "Could not create the OpenConnect browser result."
        case .createBrowserResponse:
            "Could not create the OpenConnect browser response."
        }
    }
}

public struct OpenConnectAuthFormChoiceData: Identifiable {
    public var id: String {
        value
    }

    public let value: String
    public let label: String
}

public struct OpenConnectAuthFormFieldData: Identifiable {
    public var id: String {
        submissionKey
    }

    public let submissionKey: String
    public let name: String
    public let label: String
    public let kind: String
    public let value: String
    public let options: [OpenConnectAuthFormChoiceData]
}

public struct OpenConnectAuthFormData {
    public let fields: [OpenConnectAuthFormFieldData]
}

public struct OpenConnectBrowserRequestData {
    public let url: String
    public let finalURL: String
    public let cacheID: String
    public let cookieNames: [String]
    public let earlyCookieNames: [String]
    public let headerNames: [String]
    public let callbackURLPrefixes: [String]
}

public struct OpenConnectAuthChallengeData {
    public let id: String
    public let banner: String
    public let message: String
    public let error: String
    public let form: OpenConnectAuthFormData?
    public let browser: OpenConnectBrowserRequestData?
}

public struct OpenConnectBrowserCookieData {
    public let name: String
    public let value: String
}

public struct OpenConnectBrowserHeaderData {
    public let name: String
    public let values: [String]
}

public struct OpenConnectBrowserResultData {
    public let finalURL: String
    public let cookies: [OpenConnectBrowserCookieData]
    public let headers: [OpenConnectBrowserHeaderData]
}

public struct OpenConnectTunnelInfoData {
    public let server: String
    public let flavor: String
    public let transport: String
    public let ipv4: [String]
    public let ipv6: [String]
    public let dns: [String]
    public let mtu: Int32
    public let connectedSince: Int64
}

public struct OpenConnectEndpointData: Identifiable {
    public var id: String {
        endpointTag
    }

    public let endpointTag: String
    public let state: String
    public let stateText: String
    public let authChallenge: OpenConnectAuthChallengeData?
    public let error: String
    public let tunnelInfo: OpenConnectTunnelInfoData?
}

@MainActor
@Perceptible
public final class OpenConnectStatusViewModel: BaseViewModel {
    public var endpoints: [OpenConnectEndpointData] = []
    public var isSubscribed = false

    private static let minAPIVersionOpenConnect: Int32 = 3

    @PerceptionIgnored private var statusSubscription: OpenConnectStatusSubscription?

    public func subscribe() {
        guard !isSubscribed else { return }
        isSubscribed = true

        let handler = StatusHandler(self)
        Task { [weak self] in
            do {
                let subscription = try await Task.detached { () -> OpenConnectStatusSubscription? in
                    let client = try CommandTarget.standaloneClient()
                    let apiVersion = try client.getAPIVersion()
                    guard apiVersion >= Self.minAPIVersionOpenConnect else { return nil }
                    return try client.subscribeOpenConnectStatus(handler)
                }.value
                guard let self, self.isSubscribed else {
                    try? subscription?.close()
                    return
                }
                guard let subscription else {
                    self.isSubscribed = false
                    self.endpoints = []
                    return
                }
                self.statusSubscription = subscription
            } catch {
                guard let self else { return }
                self.isSubscribed = false
                self.endpoints = []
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
        endpoints = []
    }

    public func endpoint(tag: String) -> OpenConnectEndpointData? {
        endpoints.first { $0.endpointTag == tag }
    }

    public func submitAuthFormResponse(
        endpointTag: String,
        challengeID: String,
        values: [String: String]
    ) async -> String? {
        do {
            try await Task.detached {
                guard let formValues = newOpenConnectFormValues() else {
                    throw OpenConnectBridgeError.createFormValues
                }
                for (key, value) in values {
                    formValues.add(key, value)
                }
                guard let response = newOpenConnectAuthFormResponse(formValues) else {
                    throw OpenConnectBridgeError.createFormResponse
                }
                try CommandTarget.standaloneClient().submitOpenConnectAuthResponse(
                    endpointTag,
                    challengeID,
                    response
                )
            }.value
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    public func submitBrowserResponse(
        endpointTag: String,
        challengeID: String,
        result: OpenConnectBrowserResultData
    ) async -> String? {
        do {
            try await Task.detached {
                guard let browserResult = newOpenConnectBrowserResult(result.finalURL) else {
                    throw OpenConnectBridgeError.createBrowserResult
                }
                for cookie in result.cookies {
                    browserResult.addCookie(cookie.name, cookie.value)
                }
                for header in result.headers {
                    for value in header.values {
                        browserResult.addHeader(header.name, value)
                    }
                }
                guard let response = newOpenConnectBrowserAuthResponse(browserResult) else {
                    throw OpenConnectBridgeError.createBrowserResponse
                }
                try CommandTarget.standaloneClient().submitOpenConnectAuthResponse(
                    endpointTag,
                    challengeID,
                    response
                )
            }.value
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    public func cancelAuthChallenge(endpointTag: String, challengeID: String) async -> String? {
        do {
            try await Task.detached {
                try CommandTarget.standaloneClient().cancelOpenConnectAuthChallenge(
                    endpointTag,
                    challengeID
                )
            }.value
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    private final class StatusHandler: OpenConnectStatusHandler, @unchecked Sendable {
        private weak var viewModel: OpenConnectStatusViewModel?

        init(_ viewModel: OpenConnectStatusViewModel?) {
            self.viewModel = viewModel
        }

        func onStatusUpdate(_ status: OpenConnectStatusUpdate) {
            let endpoints = Self.convertUpdate(status)
            DispatchQueue.main.async { [self] in
                guard let viewModel, viewModel.isSubscribed else { return }
                viewModel.endpoints = endpoints
            }
        }

        func onError(_ message: String) {
            DispatchQueue.main.async { [self] in
                guard let viewModel, viewModel.isSubscribed else { return }
                viewModel.isSubscribed = false
                viewModel.statusSubscription = nil
                viewModel.endpoints = []
                if !message.isEmpty {
                    viewModel.alert = AlertState(errorMessage: message)
                }
            }
        }

        private static func convertUpdate(_ status: OpenConnectStatusUpdate) -> [OpenConnectEndpointData] {
            status.endpoints.map(convertEndpoint)
        }

        private static func convertEndpoint(_ endpoint: OpenConnectEndpointStatus) -> OpenConnectEndpointData {
            OpenConnectEndpointData(
                endpointTag: endpoint.endpointTag,
                state: endpoint.state,
                stateText: endpoint.stateText,
                authChallenge: endpoint.hasAuthChallenge ? convertAuthChallenge(endpoint.authChallenge) : nil,
                error: endpoint.error,
                tunnelInfo: endpoint.hasTunnelInfo ? convertTunnelInfo(endpoint.tunnelInfo) : nil
            )
        }

        private static func convertAuthChallenge(
            _ challenge: OpenConnectAuthChallenge
        ) -> OpenConnectAuthChallengeData {
            let form: OpenConnectAuthFormData? = challenge.hasForm ? OpenConnectAuthFormData(
                fields: challenge.form.fields.map { field in
                    OpenConnectAuthFormFieldData(
                        submissionKey: field.submissionKey,
                        name: field.name,
                        label: field.label,
                        kind: field.kind,
                        value: field.value,
                        options: field.options.map { OpenConnectAuthFormChoiceData(value: $0.value, label: $0.label) }
                    )
                }
            ) : nil
            let browser: OpenConnectBrowserRequestData? = challenge.hasBrowser ? OpenConnectBrowserRequestData(
                url: challenge.browser.url,
                finalURL: challenge.browser.finalURL,
                cacheID: challenge.browser.cacheID,
                cookieNames: challenge.browser.cookieNames,
                earlyCookieNames: challenge.browser.earlyCookieNames,
                headerNames: challenge.browser.headerNames,
                callbackURLPrefixes: challenge.browser.callbackURLPrefixes
            ) : nil
            return OpenConnectAuthChallengeData(
                id: challenge.id,
                banner: challenge.banner,
                message: challenge.message,
                error: challenge.error,
                form: form,
                browser: browser
            )
        }

        private static func convertTunnelInfo(_ info: OpenConnectTunnelInfo) -> OpenConnectTunnelInfoData {
            OpenConnectTunnelInfoData(
                server: info.server,
                flavor: info.flavor,
                transport: info.transport,
                ipv4: info.iPv4,
                ipv6: info.iPv6,
                dns: info.dns,
                mtu: info.mtu,
                connectedSince: info.connectedSince
            )
        }
    }
}
