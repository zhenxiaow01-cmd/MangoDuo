import SwiftUI
import WebKit

/// Manages the CSS-cleaned WebKit video player used automatically when a Mango TV episode
/// uses FairPlay/DRM or custom encrypted MSE chunks that standalone AVPlayer cannot open.
@MainActor
public final class CleanWebKitPlayerController: NSObject, ObservableObject {
    public let webView: WKWebView
    private var lastLoadedURL: String = ""
    private var currentAspect: VideoAspectPreference = .fit

    public override init() {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.allowsInlineMediaPlayback = true
        config.allowsPictureInPictureMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.defaultWebpagePreferences.preferredContentMode = .desktop

        let script = WKUserScript(
            source: MGTVWebBridge.loadBridgeScriptSource(),
            injectionTime: .atDocumentStart,
            forMainFrameOnly: false
        )
        config.userContentController.addUserScript(script)

        self.webView = WKWebView(frame: .zero, configuration: config)
        self.webView.customUserAgent = MGTVWebBridge.desktopSafariUA
        self.webView.isOpaque = false
        self.webView.backgroundColor = .black
        self.webView.scrollView.isScrollEnabled = false
        self.webView.scrollView.bounces = false

        super.init()
        self.webView.navigationDelegate = self
    }

    public func load(urlString: String, aspect: VideoAspectPreference) {
        currentAspect = aspect
        guard urlString != lastLoadedURL, let url = URL(string: urlString) else {
            applyCleanLayout()
            return
        }
        lastLoadedURL = urlString
        webView.load(URLRequest(url: url))
    }

    public func play() {
        webView.evaluateJavaScript("window.__MGTVBridge && window.__MGTVBridge.controlVideo('play');", completionHandler: nil)
    }

    public func pause() {
        webView.evaluateJavaScript("window.__MGTVBridge && window.__MGTVBridge.controlVideo('pause');", completionHandler: nil)
    }

    public func seek(to seconds: Double) {
        webView.evaluateJavaScript("window.__MGTVBridge && window.__MGTVBridge.controlVideo('seek', \(seconds));", completionHandler: nil)
    }

    public func setRate(_ rate: Double) {
        webView.evaluateJavaScript("window.__MGTVBridge && window.__MGTVBridge.controlVideo('rate', \(rate));", completionHandler: nil)
    }

    public func setAspect(_ aspect: VideoAspectPreference) {
        currentAspect = aspect
        let value = aspect == .fill ? "fill" : "fit"
        webView.evaluateJavaScript("window.__MGTVBridge && window.__MGTVBridge.controlVideo('aspect', '\(value)');", completionHandler: nil)
    }

    private func applyCleanLayout() {
        let aspectVal = currentAspect == .fill ? "fill" : "fit"
        let js = """
        if (window.__MGTVBridge) {
          window.__MGTVBridge.applyCleanPlayerCSS();
          window.__MGTVBridge.controlVideo('aspect', '\(aspectVal)');
        }
        """
        webView.evaluateJavaScript(js, completionHandler: nil)
    }
}

extension CleanWebKitPlayerController: WKNavigationDelegate {
    nonisolated public func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        Task { @MainActor in
            self.applyCleanLayout()
            // Re-apply shortly after SPA hydration completes.
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            self.applyCleanLayout()
        }
    }
}

public struct CleanWebKitPlayerView: UIViewRepresentable {
    @ObservedObject var controller: CleanWebKitPlayerController
    public let aspectPreference: VideoAspectPreference

    public init(controller: CleanWebKitPlayerController, aspectPreference: VideoAspectPreference) {
        self.controller = controller
        self.aspectPreference = aspectPreference
    }

    public func makeUIView(context: Context) -> WKWebView {
        controller.webView
    }

    public func updateUIView(_ uiView: WKWebView, context: Context) {
        controller.setAspect(aspectPreference)
    }
}
