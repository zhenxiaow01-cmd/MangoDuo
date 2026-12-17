import SwiftUI
import WebKit

/// Official Tencent Video login sheet sharing `WKWebsiteDataStore.default()` cookies
/// so the user's own Tencent Video account & VIP tier work cleanly inside YingDuo.
public struct TencentLoginSheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var bridge: MGTVWebBridge

    @State private var loginMode: TencentLoginMode = .mobileWeb
    @State private var detectedSignIn: Bool = false

    public enum TencentLoginMode: String, CaseIterable, Identifiable {
        case mobileWeb = "微信/QQ 移动登录"
        case desktopQR = "网页扫码登录"

        public var id: String { rawValue }

        var urlString: String {
            switch self {
            case .mobileWeb: return "https://m.v.qq.com/x/m/me"
            case .desktopQR: return "https://v.qq.com/"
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
