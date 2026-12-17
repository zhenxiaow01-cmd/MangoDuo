import SwiftUI
import WebKit

/// Manages the CSS-cleaned Mobile H5 WebKit player used automatically if an episode
/// requires DRM or fails direct AVPlayer HLS playback.
/// Uses native iOS Mobile Safari mode (NOT desktop macOS UA) so Mango TV serves
/// native iOS HLS `<video>` instead of desktop MSE (preventing error 3.300101.500001.5).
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
        config.defaultWebpagePreferences.preferredContentMode = .mobile

        let script = WKUserScript(
            source: MGTVWebBridge.loadBridgeScriptSource(),
            injectionTime: .atDocumentStart,
            forMainFrameOnly: false
        )
        config.userContentController.addUserScript(script)

        self.webView = WKWebView(frame: .zero, configuration: config)
        // Use system native iOS Safari UA so Mango TV serves native HLS playback on iOS.
        self.webView.isOpaque = false
        self.webView.backgroundColor = .black
        self.webView.scrollView.isScrollEnabled = false
        self.webView.scrollView.bounces = false

        super.init()
        self.webView.navigationDelegate = self
    }

    public func load(urlString: String, aspect: VideoAspectPreference) {
        currentAspect = aspect
        let normalizedURL: String
        if urlString.contains("mgtv.com") {
            normalizedURL = urlString.replacingOccurrences(of: "://www.mgtv.com/", with: "://m.mgtv.com/")
        } else {
            normalizedURL = urlString
        }
        // Enable light vertical scroll on Tencent mobile playback page if user wants in-page quality/login controls.
        webView.scrollView.isScrollEnabled = normalizedURL.contains("qq.com")
        guard normalizedURL != lastLoadedURL, let url = URL(string: normalizedURL) else {
            applyCleanLayout()
            return
        }
        lastLoadedURL = normalizedURL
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
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            self.applyCleanLayout()
            self.play()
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
