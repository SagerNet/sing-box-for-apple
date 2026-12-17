#if !os(tvOS)
    import CryptoKit
    import Libbox
    import Library
    import Perception
    import SwiftUI
    import WebKit

    #if os(iOS)
        import UIKit
    #elseif os(macOS)
        import AppKit
    #endif

    @MainActor
    struct VPNBrowserView: View {
        @Environment(\.dismiss) private var dismiss
        @EnvironmentModel private var browserProfile: VPNBrowserProfile
        @State private var alert: AlertState?

        let request: VPNBrowserRequest
        let onResult: (VPNBrowserResult) -> Void

        var body: some View {
            VPNWebView(
                dataStore: browserProfile.dataStore(for: request.storageID),
                request: request,
                onResult: onResult,
                onError: { message in
                    var error = AlertState(errorMessage: message)
                    error.onDismiss = { dismiss() }
                    alert = error
                }
            )
            .alert($alert)
            .navigationTitle("Authentication")
            #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
            #endif
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Close") {
                            dismiss()
                        }
                    }
                }
        }
    }

    @MainActor
    private final class VPNWebViewCoordinator: NSObject, WKNavigationDelegate, WKUIDelegate,
        WKHTTPCookieStoreObserver
    {
        private struct CookieCandidate {
            let cookie: HTTPCookie
            let sequence: Int
        }

        private let request: VPNBrowserRequest
        private let onResult: (VPNBrowserResult) -> Void
        private let onError: (String) -> Void
        private let initialURL: URL?

        private let headerNames: [String]
        private let cookieNames: Set<String>
        private weak var cookieStore: WKHTTPCookieStore?
        private weak var primaryWebView: WKWebView?
        private var popupWebViews: [WKWebView] = []
        private var completed = false
        private var pendingMainNavigations: Set<ObjectIdentifier> = []
        private var successfulMainResponseURLs: [ObjectIdentifier: String] = [:]
        private var completedFinalURLs: [ObjectIdentifier: URL] = [:]
        private var finalCompletionGeneration = 0
        private var responseHeaders: [String: VPNBrowserHeader] = [:]
        private var cookieCandidates: [String: CookieCandidate] = [:]
        private var cookieSequence = 0
        private var cookieSnapshotInFlight = false
        private var cookieSnapshotPending = false

        init(
            request: VPNBrowserRequest,
            onResult: @escaping (VPNBrowserResult) -> Void,
            onError: @escaping (String) -> Void
        ) {
            self.request = request
            self.onResult = onResult
            self.onError = onError
            initialURL = URL(string: request.url)
            headerNames = request.headers.required + request.headers.alternatives
            cookieNames = Set(request.cookies.names + request.cookies.earlyNames)
        }

        func begin(in webView: WKWebView) {
            primaryWebView = webView

            guard let initialURL else {
                DispatchQueue.main.async { [weak self] in
                    self?.fail(URLError(.badURL).localizedDescription)
                }
                return
            }
            guard request.hasCookies else {
                webView.load(URLRequest(url: initialURL))
                return
            }
            let store = webView.configuration.websiteDataStore.httpCookieStore
            Task { [weak self] in
                let cookies = await store.allCookies()
                guard let self, !completed else { return }
                for cookie in cookies where cookieNames.contains(cookie.name) {
                    await store.deleteCookie(cookie)
                    guard !completed else { return }
                }
                cookieStore = store
                store.add(self)
                primaryWebView?.load(URLRequest(url: initialURL))
            }
        }

        func detach(from webView: WKWebView) {
            completed = true
            cookieStore?.remove(self)
            for popup in popupWebViews {
                popup.stopLoading()
            }
            webView.stopLoading()
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
        ) {
            if navigationAction.targetFrame?.isMainFrame != false, let url = navigationAction.request.url, matchesCallback(url) {
                decisionHandler(.cancel)
                complete(VPNBrowserResult(finalURL: url.absoluteString, cookies: [], headers: []))
                return
            }
            if request.hasCookies, navigationAction.targetFrame?.isMainFrame == true {
                clearNavigationState(for: webView)
                pendingMainNavigations.insert(ObjectIdentifier(webView))
            }
            decisionHandler(.allow)
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationResponse: WKNavigationResponse,
            decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void
        ) {
            if navigationResponse.isForMainFrame {
                pendingMainNavigations.remove(ObjectIdentifier(webView))
                if let response = navigationResponse.response as? HTTPURLResponse,
                   let url = response.url
                {
                    if response.statusCode >= 400 {
                        clearNavigationState(for: webView)
                        fail("HTTP \(response.statusCode) \(HTTPURLResponse.localizedString(forStatusCode: response.statusCode))")
                        decisionHandler(.cancel)
                        return
                    }
                    if request.hasCookies {
                        successfulMainResponseURLs[ObjectIdentifier(webView)] = url.absoluteString
                    } else if request.hasHeaders {
                        handleHeaders(response)
                    }
                }
            }
            captureCookies()
            decisionHandler(.allow)
        }

        func webView(_ webView: WKWebView, didFinish _: WKNavigation?) {
            guard request.hasCookies, let url = webView.url else { return }
            let webViewID = ObjectIdentifier(webView)
            if successfulMainResponseURLs.removeValue(forKey: webViewID) == url.absoluteString,
               url.absoluteString == request.cookies.finalURL
            {
                completedFinalURLs[webViewID] = url
                finalCompletionGeneration += 1
            } else {
                clearCompletedFinalURL(for: webView)
            }
            captureCookies()
        }

        func webView(_ webView: WKWebView, didFail _: WKNavigation?, withError error: Error) {
            clearNavigationState(for: webView)
            reportNavigationError(error)
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation _: WKNavigation?, withError error: Error) {
            clearNavigationState(for: webView)
            reportNavigationError(error)
        }

        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            clearNavigationState(for: webView)
            fail(WKError(.webContentProcessTerminated).localizedDescription)
        }

        func webView(
            _ webView: WKWebView,
            createWebViewWith configuration: WKWebViewConfiguration,
            for navigationAction: WKNavigationAction,
            windowFeatures _: WKWindowFeatures
        ) -> WKWebView? {
            if let url = navigationAction.request.url, matchesCallback(url) {
                complete(VPNBrowserResult(finalURL: url.absoluteString, cookies: [], headers: []))
                return nil
            }
            let popupWebView = WKWebView(frame: webView.bounds, configuration: configuration)
            popupWebView.navigationDelegate = self
            popupWebView.uiDelegate = self
            #if os(iOS)
                popupWebView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            #elseif os(macOS)
                popupWebView.autoresizingMask = [.width, .height]
            #endif
            webView.addSubview(popupWebView)
            popupWebViews.append(popupWebView)
            return popupWebView
        }

        func webViewDidClose(_ webView: WKWebView) {
            clearNavigationState(for: webView)
            if webView === primaryWebView {
                fail(URLError(.cancelled).localizedDescription)
                return
            }
            webView.stopLoading()
            webView.removeFromSuperview()
            popupWebViews.removeAll { $0 === webView }
        }

        func webView(
            _ webView: WKWebView,
            runJavaScriptAlertPanelWithMessage message: String,
            initiatedByFrame frame: WKFrameInfo,
            completionHandler: @escaping () -> Void
        ) {
            present(.alert(completionHandler), on: webView, message: message, frame: frame)
        }

        func webView(
            _ webView: WKWebView,
            runJavaScriptConfirmPanelWithMessage message: String,
            initiatedByFrame frame: WKFrameInfo,
            completionHandler: @escaping (Bool) -> Void
        ) {
            present(.confirm(completionHandler), on: webView, message: message, frame: frame)
        }

        func webView(
            _ webView: WKWebView,
            runJavaScriptTextInputPanelWithPrompt prompt: String,
            defaultText: String?,
            initiatedByFrame frame: WKFrameInfo,
            completionHandler: @escaping (String?) -> Void
        ) {
            present(.prompt(defaultText, completionHandler), on: webView, message: prompt, frame: frame)
        }

        func cookiesDidChange(in _: WKHTTPCookieStore) {
            captureCookies()
        }

        private func matchesCallback(_ url: URL) -> Bool {
            guard request.hasCallback else { return false }
            return request.callback.prefixes.contains { url.absoluteString.hasPrefix($0) }
        }

        private func handleHeaders(_ response: HTTPURLResponse) {
            guard !completed else { return }

            for (key, value) in response.allHeaderFields {
                let responseName = String(describing: key)
                let lowercasedName = responseName.lowercased()
                guard let requestedName = headerNames.first(where: { $0.lowercased() == lowercasedName }) else { continue }
                let values: [String]
                if let stringValues = value as? [String] {
                    values = stringValues.filter { !$0.isEmpty }
                } else {
                    let stringValue = String(describing: value)
                    values = stringValue.isEmpty ? [] : [stringValue]
                }
                guard !values.isEmpty else { continue }
                responseHeaders[lowercasedName] = VPNBrowserHeader(name: requestedName, values: values)
            }
            guard request.headers.required.allSatisfy({ responseHeaders[$0.lowercased()] != nil }),
                  request.headers.alternatives.isEmpty || request.headers.alternatives.contains(where: { responseHeaders[$0.lowercased()] != nil })
            else { return }
            let headers = headerNames.compactMap { responseHeaders[$0.lowercased()] }
            complete(VPNBrowserResult(finalURL: "", cookies: [], headers: headers))
        }

        private func captureCookies() {
            guard !completed, let cookieStore else { return }
            if cookieSnapshotInFlight {
                cookieSnapshotPending = true
                return
            }
            cookieSnapshotInFlight = true
            let startedAfterFinalGeneration = completedFinalURLs.isEmpty ? nil : finalCompletionGeneration
            cookieStore.getAllCookies { [weak self] cookies in
                DispatchQueue.main.async {
                    guard let self, !self.completed else { return }
                    self.processCookies(cookies)
                    self.cookieSnapshotInFlight = false
                    if self.completeEarlyCookieIfPresent() {
                        return
                    }
                    if startedAfterFinalGeneration == self.finalCompletionGeneration,
                       self.completeNormalCookieResultIfReady()
                    {
                        return
                    }
                    if self.cookieSnapshotPending {
                        self.cookieSnapshotPending = false
                        self.captureCookies()
                    }
                }
            }
        }

        private func processCookies(_ cookies: [HTTPCookie]) {
            var candidates: [String: CookieCandidate] = [:]
            let now = Date()
            for cookie in cookies {
                guard cookieNames.contains(cookie.name), !cookie.value.isEmpty,
                      cookie.expiresDate.map({ $0 > now }) ?? true
                else {
                    continue
                }
                let key = Self.cookieKey(cookie)
                if let candidate = cookieCandidates[key],
                   candidate.cookie.value == cookie.value,
                   candidate.cookie.isSecure == cookie.isSecure,
                   candidate.cookie.expiresDate == cookie.expiresDate
                {
                    candidates[key] = candidate
                } else {
                    cookieSequence += 1
                    candidates[key] = CookieCandidate(cookie: cookie, sequence: cookieSequence)
                }
            }
            cookieCandidates = candidates
        }

        private static func cookieKey(_ cookie: HTTPCookie) -> String {
            [cookie.name, cookie.domain.lowercased(), cookie.path].joined(separator: "\u{0}")
        }

        private func completeNormalCookieResultIfReady() -> Bool {
            guard let completedFinalURL = completedFinalURLs.values.first else { return false }
            let cookies = accumulatedCookieResult(preferredURL: completedFinalURL)
            guard !cookies.isEmpty else { return false }
            complete(VPNBrowserResult(
                finalURL: request.cookies.finalURL,
                cookies: cookies,
                headers: []
            ))
            return true
        }

        private func completeEarlyCookieIfPresent() -> Bool {
            guard pendingMainNavigations.isEmpty, let earlyCookie = earlyCookieResult() else { return false }
            complete(VPNBrowserResult(finalURL: "", cookies: [earlyCookie], headers: []))
            return true
        }

        private func earlyCookieResult() -> VPNBrowserCookie? {
            for name in request.cookies.earlyNames {
                let candidate = cookieCandidates.values
                    .filter { $0.cookie.name == name }
                    .max { $0.sequence < $1.sequence }
                if let candidate {
                    return VPNBrowserCookie(name: candidate.cookie.name, value: candidate.cookie.value)
                }
            }
            return nil
        }

        private func accumulatedCookieResult(preferredURL: URL) -> [VPNBrowserCookie] {
            request.cookies.names.compactMap { requestedName in
                guard let candidate = bestCookie(named: requestedName, preferredURL: preferredURL) else { return nil }

                return VPNBrowserCookie(name: candidate.cookie.name, value: candidate.cookie.value)
            }
        }

        private func bestCookie(named name: String, preferredURL: URL) -> CookieCandidate? {
            let rankedURLs = [preferredURL, initialURL].compactMap { $0 }
            return cookieCandidates.values.filter { $0.cookie.name == name }.min { lhs, rhs in
                let lhsRank = Self.cookieURLRank(lhs.cookie, urls: rankedURLs)
                let rhsRank = Self.cookieURLRank(rhs.cookie, urls: rankedURLs)
                if lhsRank != rhsRank {
                    return lhsRank < rhsRank
                }
                if lhsRank == Int.max {
                    return lhs.sequence > rhs.sequence
                }
                if lhs.cookie.path.count != rhs.cookie.path.count {
                    return lhs.cookie.path.count > rhs.cookie.path.count
                }
                let lhsDomain = lhs.cookie.domain.trimmingCharacters(in: CharacterSet(charactersIn: "."))
                let rhsDomain = rhs.cookie.domain.trimmingCharacters(in: CharacterSet(charactersIn: "."))
                if lhsDomain.count != rhsDomain.count {
                    return lhsDomain.count > rhsDomain.count
                }
                return lhs.sequence > rhs.sequence
            }
        }

        private static func cookieURLRank(_ cookie: HTTPCookie, urls: [URL]) -> Int {
            urls.firstIndex(where: cookie.matches(url:)) ?? Int.max
        }

        private func clearNavigationState(for webView: WKWebView) {
            pendingMainNavigations.remove(ObjectIdentifier(webView))
            successfulMainResponseURLs.removeValue(forKey: ObjectIdentifier(webView))
            clearCompletedFinalURL(for: webView)
        }

        private func clearCompletedFinalURL(for webView: WKWebView) {
            if completedFinalURLs.removeValue(forKey: ObjectIdentifier(webView)) != nil {
                finalCompletionGeneration += 1
            }
        }

        private func complete(_ result: VPNBrowserResult) {
            guard !completed else { return }
            completed = true
            cookieStore?.remove(self)
            onResult(result)
        }

        private func reportNavigationError(_ error: Error) {
            let cocoaError = error as NSError
            guard cocoaError.domain != NSURLErrorDomain || cocoaError.code != NSURLErrorCancelled else { return }
            fail(error.localizedDescription)
        }

        private func fail(_ message: String) {
            guard !completed else { return }
            completed = true
            cookieStore?.remove(self)
            onError(message)
        }

        private enum JavaScriptDialog {
            case alert(() -> Void)
            case confirm((Bool) -> Void)
            case prompt(String?, (String?) -> Void)

            var canCancel: Bool {
                switch self {
                case .alert: false
                case .confirm, .prompt: true
                }
            }

            func respond(confirmed: Bool, text: String? = nil) {
                switch self {
                case let .alert(complete):
                    complete()
                case let .confirm(complete):
                    complete(confirmed)
                case let .prompt(_, complete):
                    complete(confirmed ? text : nil)
                }
            }
        }

        private func present(_ dialog: JavaScriptDialog, on webView: WKWebView, message: String, frame: WKFrameInfo) {
            let title = String(localized: "Authentication")
            let message = frame.request.url?.host.map { "\($0)\n\n\(message)" } ?? message
            #if os(iOS)
                guard let viewController = webView.enclosingViewController else {
                    dialog.respond(confirmed: false)
                    return
                }
                let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
                if case let .prompt(defaultText, _) = dialog {
                    alert.addTextField { $0.text = defaultText }
                }
                alert.addAction(UIAlertAction(title: String(localized: "Ok"), style: .default) { [weak alert] _ in
                    dialog.respond(confirmed: true, text: alert?.textFields?.first?.text)
                })
                if dialog.canCancel {
                    alert.addAction(UIAlertAction(title: String(localized: "Cancel"), style: .cancel) { _ in
                        dialog.respond(confirmed: false)
                    })
                }
                viewController.present(alert, animated: true)
            #elseif os(macOS)
                guard let window = webView.window else {
                    dialog.respond(confirmed: false)
                    return
                }
                let alert = NSAlert()
                alert.messageText = title
                alert.informativeText = message
                alert.addButton(withTitle: String(localized: "Ok"))
                if dialog.canCancel {
                    alert.addButton(withTitle: String(localized: "Cancel"))
                }
                if case let .prompt(defaultText, _) = dialog {
                    let field = NSTextField(string: defaultText ?? "")
                    field.frame = NSRect(x: 0, y: 0, width: 280, height: 24)
                    alert.accessoryView = field
                }
                alert.beginSheetModal(for: window) { response in
                    dialog.respond(confirmed: response == .alertFirstButtonReturn, text: (alert.accessoryView as? NSTextField)?.stringValue)
                }
            #endif
        }
    }

    private extension HTTPCookie {
        func matches(url: URL) -> Bool {
            guard let host = url.host?.lowercased() else { return false }
            let normalizedDomain = domain.lowercased()
            let isDomainCookie = normalizedDomain.hasPrefix(".")
            let cookieDomain = normalizedDomain.trimmingCharacters(in: CharacterSet(charactersIn: "."))
            guard !cookieDomain.isEmpty,
                  host == cookieDomain || (isDomainCookie && host.hasSuffix("." + cookieDomain))
            else {
                return false
            }

            let requestPath = url.path.isEmpty ? "/" : url.path
            let cookiePath = path.isEmpty ? "/" : path
            let pathMatches = requestPath == cookiePath ||
                (requestPath.hasPrefix(cookiePath) &&
                    (cookiePath.hasSuffix("/") || requestPath.dropFirst(cookiePath.count).first == "/"))
            return pathMatches && (!isSecure || url.scheme?.lowercased() == "https")
        }
    }

    #if os(iOS)
        private extension UIView {
            var enclosingViewController: UIViewController? {
                var currentResponder: UIResponder? = self
                while let responder = currentResponder {
                    if let viewController = responder as? UIViewController {
                        return viewController
                    }
                    currentResponder = responder.next
                }
                return nil
            }
        }
    #endif

    @MainActor
    private func makeWebView(
        coordinator: VPNWebViewCoordinator,
        dataStore: WKWebsiteDataStore
    ) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = dataStore
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = true
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = coordinator
        webView.uiDelegate = coordinator
        coordinator.begin(in: webView)
        return webView
    }

    @MainActor
    @Perceptible
    final class VPNBrowserProfile {
        @PerceptionIgnored private var store: WKWebsiteDataStore?

        func dataStore(for storageKey: String) -> WKWebsiteDataStore {
            if #available(iOS 17.0, macOS 14.0, *) {
                let identifier = browserDataStoreIdentifier(for: storageKey)
                if let store, store.identifier == identifier {
                    return store
                }
                let dataStore = WKWebsiteDataStore(forIdentifier: identifier)
                store = dataStore
                return dataStore
            } else {
                return .default()
            }
        }

        private func browserDataStoreIdentifier(for storageKey: String) -> UUID {
            var digest = Array(SHA256.hash(data: Data("openconnect-browser:\(storageKey)".utf8)))
            digest[6] = (digest[6] & 0x0F) | 0x50
            digest[8] = (digest[8] & 0x3F) | 0x80
            return UUID(uuid: (
                digest[0], digest[1], digest[2], digest[3],
                digest[4], digest[5], digest[6], digest[7],
                digest[8], digest[9], digest[10], digest[11],
                digest[12], digest[13], digest[14], digest[15]
            ))
        }
    }

    #if os(iOS)
        private struct VPNWebView: UIViewRepresentable {
            let dataStore: WKWebsiteDataStore
            let request: VPNBrowserRequest
            let onResult: (VPNBrowserResult) -> Void
            let onError: (String) -> Void

            func makeCoordinator() -> VPNWebViewCoordinator {
                VPNWebViewCoordinator(request: request, onResult: onResult, onError: onError)
            }

            func makeUIView(context: Context) -> WKWebView {
                makeWebView(coordinator: context.coordinator, dataStore: dataStore)
            }

            func updateUIView(_: WKWebView, context _: Context) {}

            static func dismantleUIView(_ uiView: WKWebView, coordinator: VPNWebViewCoordinator) {
                coordinator.detach(from: uiView)
            }
        }
    #elseif os(macOS)
        private struct VPNWebView: NSViewRepresentable {
            let dataStore: WKWebsiteDataStore
            let request: VPNBrowserRequest
            let onResult: (VPNBrowserResult) -> Void
            let onError: (String) -> Void

            func makeCoordinator() -> VPNWebViewCoordinator {
                VPNWebViewCoordinator(request: request, onResult: onResult, onError: onError)
            }

            func makeNSView(context: Context) -> WKWebView {
                makeWebView(coordinator: context.coordinator, dataStore: dataStore)
            }

            func updateNSView(_: WKWebView, context _: Context) {}

            static func dismantleNSView(_ nsView: WKWebView, coordinator: VPNWebViewCoordinator) {
                coordinator.detach(from: nsView)
            }
        }
    #endif
#endif
