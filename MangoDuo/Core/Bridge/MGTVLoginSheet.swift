import SwiftUI
import WebKit

/// Presents Mango TV's official web login page sharing `WKWebsiteDataStore.default()`
/// so the user's own account & VIP entitlement sync seamlessly to the native app.
public struct MGTVLoginSheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var bridge: MGTVWebBridge

    public init(bridge: MGTVWebBridge = .shared) {
        self.bridge = bridge
    }

    public var body: some View {
        NavigationStack {
            MGTVLoginWebView()
                .ignoresSafeArea(edges: .bottom)
                .navigationTitle("登录芒果TV账号")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("关闭") { dismiss() }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("已完成登录") {
                            Task {
                                await bridge.refreshLoginStatus()
                                dismiss()
                            }
                        }
                    }
                }
        }
    }
}

private struct MGTVLoginWebView: UIViewRepresentable {
    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.defaultWebpagePreferences.preferredContentMode = .mobile
        let webView = WKWebView(frame: .zero, configuration: config)
        if let url = URL(string: "https://i.mgtv.com/account/login") {
            webView.load(URLRequest(url: url))
        }
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}
}
