import Combine
import Foundation
import SwiftUI

public enum PlaybackEnginePreference: String, CaseIterable, Identifiable, Codable {
    case auto = "自动（优先原生，加密流自动兜底）"
    case nativePreferred = "优先原生 AVPlayer"
    case webKitCompatible = "兼容模式（净化 WebKit 播放器）"

    public var id: String { rawValue }
}

public enum ActivePlaybackEngine: String, Equatable {
    case nativeAVPlayer = "原生 AVPlayer"
    case webKitFallback = "WebKit 兼容引擎"
}

public enum AmbientLightLevel: String, CaseIterable, Identifiable, Codable {
    case off = "关闭"
    case subtle = "很暗"
    case medium = "适中"
    case bright = "明亮"

    public var id: String { rawValue }

    public var opacity: Double {
        switch self {
        case .off: return 0
        case .subtle: return 0.25
        case .medium: return 0.45
        case .bright: return 0.68
        }
    }
}

public enum VideoAspectPreference: String, CaseIterable, Identifiable, Codable {
    case fit = "原始比例"
    case fill = "铺满画面"

    public var id: String { rawValue }
}

public enum AppAppearancePreference: String, CaseIterable, Identifiable, Codable {
    case system = "跟随系统"
    case dark = "深色影院"
    case light = "浅色模式"

    public var id: String { rawValue }

    public var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .dark: return .dark
        case .light: return .light
        }
    }
}

/// Persisted user settings for playback, Duo layout, ambient light, and danmaku.
@MainActor
public final class PlayerUserPreferences: ObservableObject {
    private enum Keys {
        static let enginePreference = "md.enginePreference"
        static let ambientLight = "md.ambientLight"
        static let aspectPreference = "md.aspectPreference"
        static let appearance = "md.appearance"
        static let backgroundAudio = "md.backgroundAudio"
        static let autoPiPOnCleanScreen = "md.autoPiP"
        static let danmakuEnabled = "md.danmakuEnabled"
        static let danmakuOpacity = "md.danmakuOpacity"
        static let danmakuFontSize = "md.danmakuFontSize"
        static let danmakuAreaFraction = "md.danmakuAreaFraction"
        static let defaultPlaybackRate = "md.defaultRate"
        static let preferredQuality = "md.preferredQuality"
        static let autoPlayNext = "md.autoPlayNext"
        static let skipIntroSeconds = "md.skipIntroSeconds"
        static let skipOutroSeconds = "md.skipOutroSeconds"
        static let showFloatingClock = "md.showFloatingClock"
    }

    @Published public var enginePreference: PlaybackEnginePreference {
        didSet { UserDefaults.standard.set(enginePreference.rawValue, forKey: Keys.enginePreference) }
    }
    @Published public var ambientLight: AmbientLightLevel {
        didSet { UserDefaults.standard.set(ambientLight.rawValue, forKey: Keys.ambientLight) }
    }
    @Published public var aspectPreference: VideoAspectPreference {
        didSet { UserDefaults.standard.set(aspectPreference.rawValue, forKey: Keys.aspectPreference) }
    }
    @Published public var appearance: AppAppearancePreference {
        didSet { UserDefaults.standard.set(appearance.rawValue, forKey: Keys.appearance) }
    }
    @Published public var backgroundAudioEnabled: Bool {
        didSet { UserDefaults.standard.set(backgroundAudioEnabled, forKey: Keys.backgroundAudio) }
    }
    @Published public var autoPiPOnCleanScreen: Bool {
        didSet { UserDefaults.standard.set(autoPiPOnCleanScreen, forKey: Keys.autoPiPOnCleanScreen) }
    }
    @Published public var danmakuEnabled: Bool {
        didSet { UserDefaults.standard.set(danmakuEnabled, forKey: Keys.danmakuEnabled) }
    }
    @Published public var danmakuOpacity: Double {
        didSet { UserDefaults.standard.set(danmakuOpacity, forKey: Keys.danmakuOpacity) }
    }
    @Published public var danmakuFontSize: Double {
        didSet { UserDefaults.standard.set(danmakuFontSize, forKey: Keys.danmakuFontSize) }
    }
    @Published public var danmakuAreaFraction: Double {
        didSet { UserDefaults.standard.set(danmakuAreaFraction, forKey: Keys.danmakuAreaFraction) }
    }
    @Published public var defaultPlaybackRate: Double {
        didSet { UserDefaults.standard.set(defaultPlaybackRate, forKey: Keys.defaultPlaybackRate) }
    }
    @Published public var preferredQualityName: String {
        didSet { UserDefaults.standard.set(preferredQualityName, forKey: Keys.preferredQuality) }
    }
    @Published public var autoPlayNextEpisode: Bool {
        didSet { UserDefaults.standard.set(autoPlayNextEpisode, forKey: Keys.autoPlayNext) }
    }
    @Published public var skipIntroSeconds: Double {
        didSet { UserDefaults.standard.set(skipIntroSeconds, forKey: Keys.skipIntroSeconds) }
    }
    @Published public var skipOutroSeconds: Double {
        didSet { UserDefaults.standard.set(skipOutroSeconds, forKey: Keys.skipOutroSeconds) }
    }
    @Published public var showFloatingClock: Bool {
        didSet { UserDefaults.standard.set(showFloatingClock, forKey: Keys.showFloatingClock) }
    }

    public init() {
        let ud = UserDefaults.standard
        self.enginePreference = PlaybackEnginePreference(rawValue: ud.string(forKey: Keys.enginePreference) ?? "") ?? .auto
        self.ambientLight = AmbientLightLevel(rawValue: ud.string(forKey: Keys.ambientLight) ?? "") ?? .medium
        self.aspectPreference = VideoAspectPreference(rawValue: ud.string(forKey: Keys.aspectPreference) ?? "") ?? .fit
        self.appearance = AppAppearancePreference(rawValue: ud.string(forKey: Keys.appearance) ?? "") ?? .dark
        self.backgroundAudioEnabled = ud.object(forKey: Keys.backgroundAudio) as? Bool ?? false
        self.autoPiPOnCleanScreen = ud.object(forKey: Keys.autoPiPOnCleanScreen) as? Bool ?? true
        self.danmakuEnabled = ud.object(forKey: Keys.danmakuEnabled) as? Bool ?? true
        self.danmakuOpacity = ud.object(forKey: Keys.danmakuOpacity) as? Double ?? 0.85
        self.danmakuFontSize = ud.object(forKey: Keys.danmakuFontSize) as? Double ?? 16
        self.danmakuAreaFraction = ud.object(forKey: Keys.danmakuAreaFraction) as? Double ?? 0.45
        self.defaultPlaybackRate = ud.object(forKey: Keys.defaultPlaybackRate) as? Double ?? 1.0
        self.preferredQualityName = ud.string(forKey: Keys.preferredQuality) ?? "自动最高"
        self.autoPlayNextEpisode = ud.object(forKey: Keys.autoPlayNext) as? Bool ?? true
        self.skipIntroSeconds = ud.object(forKey: Keys.skipIntroSeconds) as? Double ?? 0
        self.skipOutroSeconds = ud.object(forKey: Keys.skipOutroSeconds) as? Double ?? 0
        self.showFloatingClock = ud.object(forKey: Keys.showFloatingClock) as? Bool ?? true
    }
}
