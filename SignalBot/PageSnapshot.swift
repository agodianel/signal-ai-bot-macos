import AppKit
import WebKit

/// Opens a public web page out of sight, without cookies or sign-ins, and returns its text and a picture.
final class PageSnapshot: NSObject, WKNavigationDelegate {
    struct Page { let text: String; let picture: Data? }

    private var finished: CheckedContinuation<Void, Error>?

    /// WebKit doesn't use the proxy for this Mac's own addresses, so they're blocked before any request is made.
    private static let blocked: String = {
        let hosts = [#"localhost\.?"#, #"[^/:]*\.localhost\.?"#, #"[^/:]*\.local\.?"#, #"127\."#, #"0\."#, #"10\."#, #"192\.168\."#, #"169\.254\."#, #"172\.1[6-9]\."#, #"172\.2[0-9]\."#, #"172\.3[01]\."#, #"\["#]
        let rules = hosts.map { host in ["trigger": ["url-filter": "^[a-z]+://([^/@]*@)?" + host + (host.hasSuffix("?") ? "[:/]" : "")], "action": ["type": "block"]] }
        return String(decoding: (try? JSONSerialization.data(withJSONObject: rules)) ?? Data(), as: UTF8.self)
    }()

    static func take(_ address: String) async throws -> Page {
        guard let url = LinkCheck.isPublic(address) else { throw AppError("Only public web pages can be opened.") }
        return try await PageSnapshot().load(url)
    }

    private func load(_ url: URL) async throws -> Page {
        let setup = WKWebViewConfiguration()
        let filter = try WebFilter(), store = WKWebsiteDataStore.nonPersistent()
        defer { filter.stop() }
        store.proxyConfigurations = [filter.proxy]
        setup.websiteDataStore = store
        setup.mediaTypesRequiringUserActionForPlayback = .all
        // Peer connections don't use the proxy, so pages can't have them.
        setup.userContentController.addUserScript(WKUserScript(source: """
        for (const name of ['RTCPeerConnection', 'webkitRTCPeerConnection', 'RTCDataChannel']) { try { Object.defineProperty(window, name, { value: undefined, writable: false, configurable: false }) } catch (e) {} }
        """, injectionTime: .atDocumentStart, forMainFrameOnly: false))
        guard let rules = try await WKContentRuleListStore.default().compileContentRuleList(forIdentifier: "private-addresses", encodedContentRuleList: Self.blocked) else { throw AppError("The page filter couldn't start.") }
        setup.userContentController.add(rules)
        let view = WKWebView(frame: CGRect(x: 0, y: 0, width: 1200, height: 1500), configuration: setup)
        view.navigationDelegate = self
        let limit = Task { [weak self] in
            try await Task.sleep(for: .seconds(45))
            self?.finish(AppError("The page took too long to load."))
        }
        defer { limit.cancel(); view.stopLoading() }
        try await withCheckedThrowingContinuation { finished = $0; view.load(URLRequest(url: url, timeoutInterval: 40)) }
        try await Task.sleep(for: .seconds(3))      // many pages fill in their content after loading

        let text = try await view.evaluateJavaScript("document.body ? document.body.innerText : ''") as? String ?? ""
        let height = (try? await view.evaluateJavaScript("document.documentElement.scrollHeight") as? Double) ?? 1500
        view.frame.size.height = min(max(height, 800), 4000)
        try await Task.sleep(for: .milliseconds(500))
        let image = try? await view.takeSnapshot(configuration: nil)
        let picture = image?.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:))?.representation(using: .jpeg, properties: [.compressionFactor: 0.85])
        return Page(text: String(text.prefix(60_000)), picture: picture)
    }

    private func finish(_ error: Error? = nil) {
        let waiting = finished
        finished = nil
        if let error { waiting?.resume(throwing: error) } else { waiting?.resume() }
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard let url = action.request.url, action.shouldPerformDownload == false else { return .cancel }
        return url.scheme == "about" || LinkCheck.isPublic(url.absoluteString) != nil ? .allow : .cancel
    }
    func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse) async -> WKNavigationResponsePolicy {
        if response.isForMainFrame, let status = (response.response as? HTTPURLResponse)?.statusCode, status >= 400 {
            finish(AppError("The website answered with error \(status)."))
            return .cancel
        }
        return response.canShowMIMEType ? .allow : .cancel
    }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { finish() }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { finish(error) }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { finish(error) }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { finish(AppError("The page couldn't be shown.")) }
}
