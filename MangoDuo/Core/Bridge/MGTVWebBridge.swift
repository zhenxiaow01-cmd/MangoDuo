import Combine
import Foundation
import SwiftUI
import WebKit

/// Hidden WKWebView host modeled after DouDuo's hybrid architecture:
/// maintains an authenticated mgtv.com desktop Safari session, observes authorized stream
/// responses, and executes same-origin fetch requests on behalf of native SwiftUI views.
@MainActor
public final class MGTVWebBridge: NSObject, ObservableObject {
    public static let shared = MGTVWebBridge()
    public static let desktopSafariUA = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15"

    @Published public private(set) var isReady: Bool = false
    @Published public private(set) var account: MGTVUserAccount = .guest
    @Published public private(set) var tencentAccount: MGTVUserAccount = MGTVUserAccount(
        isLoggedIn: false,
        nickname: "未登录",
        avatarURL: "",
        isVIP: false,
        vipLabel: "登录你自己的腾讯视频账号以同步会员权益"
    )
    @Published public private(set) var lastObservedStreamPayloads: [String: Data] = [:]

    public let webView: WKWebView
    private var readyContinuations: [CheckedContinuation<Void, Never>] = []

    private override init() {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.defaultWebpagePreferences.preferredContentMode = .desktop

        let controller = WKUserContentController()
        let scriptSource = MGTVWebBridge.loadBridgeScriptSource()
        let userScript = WKUserScript(source: scriptSource, injectionTime: .atDocumentStart, forMainFrameOnly: false)
        controller.addUserScript(userScript)
        config.userContentController = controller

        self.webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 1, height: 1), configuration: config)
        self.webView.customUserAgent = MGTVWebBridge.desktopSafariUA
        self.webView.isOpaque = false
        self.webView.alpha = 0.01

        super.init()
        config.userContentController.add(self, name: "mgtvBridge")
        self.webView.navigationDelegate = self
        bootstrap()
    }

    public func bootstrap() {
        guard let url = URL(string: "https://www.mgtv.com/") else { return }
        webView.load(URLRequest(url: url))
    }

    public func waitUntilReady(timeoutSeconds: Double = 6.0) async {
        if isReady { return }
        await withCheckedContinuation { continuation in
            readyContinuations.append(continuation)
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(timeoutSeconds * 1_000_000_000))
                self?.flushReadyContinuations()
            }
        }
    }

    public func callBridgeJSON(_ jsExpression: String) async throws -> Data {
        await waitUntilReady()
        let result = try await webView.callAsyncJavaScript(
            "return await (\(jsExpression));",
            arguments: [:],
            in: nil,
            contentWorld: .page
        )
        if let jsonString = result as? String, let data = jsonString.data(using: .utf8) {
            return data
        }
        if let dict = result as? [String: Any], JSONSerialization.isValidJSONObject(dict) {
            return try JSONSerialization.data(withJSONObject: dict)
        }
        return Data("{}".utf8)
    }

    public func refreshLoginStatus() async {
        // Direct native URLSession lookup with shared cookies is faster and avoids CORS/hydration lag.
        async let tencentCheck: Void = refreshTencentLoginStatus()
        let nativeAccount = await MGTVNativeAPI.shared.fetchAccountInfo()
        if nativeAccount.isLoggedIn {
            self.account = nativeAccount
            _ = await tencentCheck
            return
        }
        do {
            let data = try await callBridgeJSON("window.__MGTVBridge.getLoginStatus()")
            if let decoded = try? JSONDecoder().decode(MGTVUserAccount.self, from: data) {
                self.account = decoded
            }
        } catch {
            // Keep existing status if offline.
        }
        _ = await tencentCheck
    }

    public func refreshTencentLoginStatus() async {
        self.tencentAccount = await TencentVideoAPI.shared.fetchAccountInfo()
    }

    public func signOutTencent() async {
        await TencentVideoAPI.shared.signOut()
        self.tencentAccount = await TencentVideoAPI.shared.fetchAccountInfo()
    }

    public func exportCookieHeader(for domain: String = "mgtv.com") async -> String {
        let cookies = await WKWebsiteDataStore.default().httpCookieStore.allCookies()
        let filtered = cookies.filter { $0.domain.contains(domain) }
        return filtered.map { "\($0.name)=\($0.value)" }.joined(separator: "; ")
    }

    public func signOut() async {
        let store = WKWebsiteDataStore.default()
        let records = await store.dataRecords(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes())
        let mgtvRecords = records.filter { $0.displayName.contains("mgtv") || $0.displayName.contains("hitv") }
        await store.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), for: mgtvRecords)
        account = .guest
        bootstrap()
    }

    public static func loadBridgeScriptSource() -> String {
        if let url = Bundle.main.url(forResource: "mgtv-bridge", withExtension: "js"),
           let text = try? String(contentsOf: url, encoding: .utf8) {
            return text
        }
        return "window.__MGTVBridge = window.__MGTVBridge || {};"
    }

    private func flushReadyContinuations() {
        guard !readyContinuations.isEmpty else { return }
        let pending = readyContinuations
        readyContinuations.removeAll()
        for cont in pending {
            cont.resume()
        }
    }
}

extension MGTVWebBridge: WKNavigationDelegate {
    nonisolated public func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        Task { @MainActor in
            self.isReady = true
            self.flushReadyContinuations()
            await self.refreshLoginStatus()
        }
    }
}

extension MGTVWebBridge: WKScriptMessageHandler {
    nonisolated public func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == "mgtvBridge", let body = message.body as? [String: Any],
              let type = body["type"] as? String else { return }

        Task { @MainActor in
            switch type {
            case "bridgeReady":
                self.isReady = true
                self.flushReadyContinuations()
            case "streamObserved":
                if let payload = body["payload"] as? [String: Any],
                   let vid = payload["videoId"] as? String,
                   let streamObj = payload["payload"],
                   JSONSerialization.isValidJSONObject(streamObj),
                   let data = try? JSONSerialization.data(withJSONObject: streamObj) {
                    self.lastObservedStreamPayloads[vid] = data
                }
            default:
                break
            }
        }
    }
}

/// Mounts the 1x1 hidden WKWebView into the root SwiftUI window so WebKit stays active.
public struct HiddenMGTVBridgeHostView: UIViewRepresentable {
    public init() {}

    public func makeUIView(context: Context) -> WKWebView {
        MGTVWebBridge.shared.webView
    }

    public func updateUIView(_ uiView: WKWebView, context: Context) {}
}
