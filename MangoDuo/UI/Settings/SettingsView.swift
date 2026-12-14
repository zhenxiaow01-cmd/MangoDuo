import SwiftUI

public struct SettingsView: View {
    @ObservedObject var postureStore: DuoPostureStore
    @ObservedObject var preferences: PlayerUserPreferences
    @ObservedObject var webBridge: MGTVWebBridge
    @ObservedObject var dataService: MGTVDataService

    @State private var showLoginSheet: Bool = false

    public var body: some View {
        NavigationStack {
            Form {
                Section("芒果TV 账号与会员权益") {
                    HStack(spacing: 12) {
                        Image(systemName: webBridge.account.isLoggedIn ? "person.crop.circle.fill.badge.checkmark" : "person.crop.circle")
                            .font(.largeTitle)
                            .foregroundStyle(webBridge.account.isLoggedIn ? .orange : .secondary)

                        VStack(alignment: .leading, spacing: 3) {
                            Text(webBridge.account.nickname)
                                .font(.headline)
                            Text(webBridge.account.vipLabel)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    Button(webBridge.account.isLoggedIn ? "重新登录 / 刷新会话" : "登录芒果TV官方账号") {
                        showLoginSheet = true
                    }

                    if webBridge.account.isLoggedIn {
                        Button("退出登录并清除本地会话", role: .destructive) {
                            Task { await webBridge.signOut() }
                        }
                    }
                }

                Section("播放引擎与增强") {
                    Picker("默认首选清晰度", selection: $preferences.preferredQualityName) {
                        ForEach(["自动最高", "4K 臻彩", "蓝光 1080P", "超清 720P", "高清", "标清"], id: \.self) { q in
                            Text(q).tag(q)
                        }
                    }

                    Picker("播放引擎策略", selection: $preferences.enginePreference) {
                        ForEach(PlaybackEnginePreference.allCases) { mode in
                            Text(mode.rawValue).tag(mode)
                        }
                    }

                    Picker("黑边环境光", selection: $preferences.ambientLight) {
                        ForEach(AmbientLightLevel.allCases) { level in
                            Text(level.rawValue).tag(level)
                        }
                    }

                    Picker("画面比例", selection: $preferences.aspectPreference) {
                        ForEach(VideoAspectPreference.allCases) { aspect in
                            Text(aspect.rawValue).tag(aspect)
                        }
                    }

                    Toggle("播完自动连播下一集", isOn: $preferences.autoPlayNextEpisode)
                    Picker("自动跳过片头", selection: $preferences.skipIntroSeconds) {
                        Text("关闭").tag(0.0)
                        Text("30 秒").tag(30.0)
                        Text("60 秒").tag(60.0)
                        Text("90 秒").tag(90.0)
                        Text("120 秒").tag(120.0)
                        Text("150 秒").tag(150.0)
                    }
                    Picker("自动跳过片尾（触发下集倒计时）", selection: $preferences.skipOutroSeconds) {
                        Text("关闭（片尾前 12 秒提示）").tag(0.0)
                        Text("30 秒").tag(30.0)
                        Text("60 秒").tag(60.0)
                        Text("90 秒").tag(90.0)
                        Text("120 秒").tag(120.0)
                    }
                    Toggle("后台继续播放音频", isOn: $preferences.backgroundAudioEnabled)
                    Toggle("清屏退后台自动画中画", isOn: $preferences.autoPiPOnCleanScreen)
                    Toggle("全屏沉浸悬浮时钟/电量", isOn: $preferences.showFloatingClock)
                }

                Section("弹幕设置") {
                    Toggle("开启弹幕", isOn: $preferences.danmakuEnabled)
                    VStack(alignment: .leading) {
                        Text("字号：\(Int(preferences.danmakuFontSize)) pt")
                            .font(.caption)
                        Slider(value: $preferences.danmakuFontSize, in: 12...24, step: 1)
                    }
                    VStack(alignment: .leading) {
                        Text("不透明度：\(Int(preferences.danmakuOpacity * 100))%")
                            .font(.caption)
                        Slider(value: $preferences.danmakuOpacity, in: 0.25...1.0, step: 0.05)
                    }
                    VStack(alignment: .leading) {
                        Text("显示区域：顶部 \(Int(preferences.danmakuAreaFraction * 100))%")
                            .font(.caption)
                        Slider(value: $preferences.danmakuAreaFraction, in: 0.25...0.85, step: 0.05)
                    }
                }

                Section("iPhone Duo 折叠屏适配诊断") {
                    Picker("应用外观", selection: $preferences.appearance) {
                        ForEach(AppAppearancePreference.allCases) { item in
                            Text(item.rawValue).tag(item)
                        }
                    }

                    LabeledContent("当前识别姿态", value: postureStore.lastResolvedLayout?.posture.displayName ?? "检测中")
                    LabeledContent("铰链实时状态", value: postureStore.hingeStatusLabel)
                    if let size = postureStore.lastResolvedLayout?.containerSize {
                        LabeledContent("视口尺寸", value: "\(Int(size.width)) × \(Int(size.height)) pt")
                    }
                    Toggle("显示折痕避让与铰链调试层", isOn: $postureStore.showDebugOverlay)
                }

                Section("关于芒多 (MangoDuo)") {
                    LabeledContent("版本", value: "0.4.0 (iOS 27.2 SDK)")
                    Text("非官方开源第三方客户端，参考 DouDuo / GuoDuo 折叠屏适配理念。不存储内容、不绕过会员与版权保护，仅用于个人学习与 iPhone Duo 大屏体验优化。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("设置")
            .sheet(isPresented: $showLoginSheet) {
                MGTVLoginSheet(bridge: webBridge)
            }
        }
    }
}
