import SwiftUI
import WebKit

/// Official Mango TV login sheet supporting both Mobile SMS login and Desktop QR scan login,
/// automatically polling shared `WKWebsiteDataStore.default()` cookies to detect VIP sign-in.
public struct MGTVLoginSheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var bridge: MGTVWebBridge

    @State private var loginMode: LoginPageMode = .mobileSMS
    @State private var detectedCookieSignIn: Bool = false

    public enum LoginPageMode: String, CaseIterable, Identifiable {
        case mobileSMS = "手机号/验证码"
        case desktopQR = "网页扫码登录"

        public var id: String { rawValue }

        var urlString: String {
            switch self {
            case .mobileSMS: return "https://i.mgtv.com/account/login"
            case .desktopQR: return "https://www.mgtv.com/i"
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
                    ForEach(LoginPageMode.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)

                if detectedCookieSignIn || bridge.account.isLoggedIn {
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark.seal.fill")
                            .foregroundStyle(.green)
                        Text(bridge.account.isVIP ? "已识别芒果 VIP 账号，点右上角完成即可解锁高画质" : "已检测到登录凭证，点右上角完成同步会话")
                            .font(.caption.weight(.medium))
                        Spacer()
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(Color.green.opacity(0.15))
                }

                MGTVLoginWebView(mode: loginMode)
                    .id(loginMode)
                    .ignoresSafeArea(edges: .bottom)
            }
            .navigationTitle("登录芒果TV账号")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") {
                        Task {
                            await bridge.refreshLoginStatus()
                            dismiss()
                        }
                    }
                    .fontWeight(.semibold)
                }
            }
            .task {
                // Poll shared WebKit cookie store gently while sheet is visible.
                while !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 2_000_000_000)
                    let cookie = await MGTVNativeAPI.shared.currentCookieHeader()
                    if cookie.contains("mgtv_ticket") || cookie.contains("HDCN") {
                        detectedCookieSignIn = true
                        await bridge.refreshLoginStatus()
                    }
                }
            }
        }
    }
}

private struct MGTVLoginWebView: UIViewRepresentable {
    let mode: MGTVLoginSheet.LoginPageMode

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.defaultWebpagePreferences.preferredContentMode = mode == .desktopQR ? .desktop : .mobile
        let webView = WKWebView(frame: .zero, configuration: config)
        if mode == .desktopQR {
            webView.customUserAgent = MGTVWebBridge.desktopSafariUA
        }
        if let url = URL(string: mode.urlString) {
            webView.load(URLRequest(url: url))
        }
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}
}
