import SwiftUI
import UIKit
import WebKit

/// Official Tencent Video login sheet sharing `WKWebsiteDataStore.default()` cookies
/// so the user's own Tencent Video account & VIP tier work cleanly inside YingDuo.
public struct TencentLoginSheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var bridge: MGTVWebBridge

    @State private var loginMode: TencentLoginMode = .qqMobile
    @State private var detectedSignIn: Bool = false

    public enum TencentLoginMode: String, CaseIterable, Identifiable {
        case qqMobile = "QQ 移动登录"
        case webQR = "微信/QQ 网页扫码"

        public var id: String { rawValue }

        var urlString: String {
            switch self {
            case .qqMobile:
                // Verified live HTTP 200 official Tencent Video (appid=532001604) mobile QQ login page
                return "https://ui.ptlogin2.qq.com/cgi-bin/login?appid=532001604&style=9&s_url=https%3A%2F%2Fm.v.qq.com%2F"
            case .webQR:
                // Verified live HTTP 200 desktop Tencent Video account page (opens WeChat + QQ QR login modal)
                return "https://v.qq.com/biu/u/history/"
            }
        }
    }

    public init(bridge: MGTVWebBridge = .shared) {
        self.bridge = bridge
    }

    public var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("登录方式", selection: $loginMode) {
                    ForEach(TencentLoginMode.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)

                if detectedSignIn || bridge.tencentAccount.isLoggedIn {
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark.seal.fill")
                            .foregroundStyle(.cyan)
                        Text("已检测到腾讯视频登录态，点右上角「完成」即可同步观看")
                            .font(.caption.weight(.medium))
                        Spacer()
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(Color.cyan.opacity(0.14))
                } else {
                    HStack(spacing: 6) {
                        Image(systemName: "info.circle")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Text(loginMode == .qqMobile ? "支持 QQ 账号密码登录；若需微信扫码请切换右侧标签" : "如未自动弹出登录框，请点页面右上角「登录」图标")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Spacer()
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 6)
                }

                TencentLoginWebView(mode: loginMode)
                    .id(loginMode)
                    .ignoresSafeArea(edges: .bottom)
            }
            .navigationTitle("登录腾讯视频账号")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") {
                        Task {
                            await bridge.refreshTencentLoginStatus()
                            dismiss()
                        }
                    }
                    .fontWeight(.semibold)
                }
            }
            .task {
                while !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 2_000_000_000)
                    let acc = await TencentVideoAPI.shared.fetchAccountInfo()
                    if acc.isLoggedIn {
                        detectedSignIn = true
                        await bridge.refreshTencentLoginStatus()
                    }
                }
            }
        }
    }
}

private struct TencentLoginWebView: UIViewRepresentable {
    let mode: TencentLoginSheet.TencentLoginMode

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.defaultWebpagePreferences.preferredContentMode = mode == .webQR ? .desktop : .mobile
        config.preferences.javaScriptCanOpenWindowsAutomatically = true
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.uiDelegate = context.coordinator
        webView.navigationDelegate = context.coordinator
        if mode == .webQR {
            webView.customUserAgent = MGTVWebBridge.desktopSafariUA
        }
        if let url = URL(string: mode.urlString) {
            webView.load(URLRequest(url: url))
        }
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKUIDelegate, WKNavigationDelegate {
        // Ensure target="_blank" / window.open() OAuth login popups load seamlessly in the same WebView.
        func webView(
            _ webView: WKWebView,
            createWebViewWith configuration: WKWebViewConfiguration,
            for navigationAction: WKNavigationAction,
            windowFeatures: WKWindowFeatures
        ) -> WKWebView? {
            if navigationAction.targetFrame == nil {
                webView.load(navigationAction.request)
            }
            return nil
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
        ) {
            if let url = navigationAction.request.url,
               let scheme = url.scheme?.lowercased(),
               scheme != "http", scheme != "https", scheme != "about" {
                // Allow jumping to native QQ / WeChat app for one-tap OAuth authorization if installed.
                if ["wtloginmqq", "mqq", "mqqapi", "weixin", "wechat"].contains(scheme) {
                    UIApplication.shared.open(url, options: [:], completionHandler: nil)
                }
                decisionHandler(.cancel)
                return
            }
            decisionHandler(.allow)
        }
    }
}
