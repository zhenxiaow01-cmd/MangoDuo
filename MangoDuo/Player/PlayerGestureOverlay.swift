import AVFoundation
import MediaPlayer
import SwiftUI
import UIKit

/// Adjusts iOS system output volume smoothly via an off-screen `MPVolumeView` slider.
@MainActor
private final class SystemVolumeHelper {
    static let shared = SystemVolumeHelper()
    private let volumeView: MPVolumeView
    private var volumeSlider: UISlider? {
        volumeView.subviews.compactMap { $0 as? UISlider }.first
    }

    private init() {
        let view = MPVolumeView(frame: CGRect(x: -2000, y: -2000, width: 120, height: 40))
        view.alpha = 0.01
        self.volumeView = view
    }

    var currentVolume: Float {
        AVAudioSession.sharedInstance().outputVolume
    }

    func setVolume(_ value: Float) {
        let clamped = min(max(value, 0), 1)
        if volumeView.superview == nil,
           let window = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .flatMap(\.windows)
            .first(where: \.isKeyWindow) {
            window.addSubview(volumeView)
        }
        volumeSlider?.setValue(clamped, animated: false)
    }
}

/// Complete DouDuo + Netflix gesture surface:
/// - Single tap: toggle controls (never triggers 2x!)
/// - Double tap: play/pause
/// - Horizontal drag: scrub seek with preview
/// - Left-half vertical drag: adjust screen brightness with Liquid Glass HUD
/// - Right-half vertical drag: adjust system volume with Liquid Glass HUD
/// - True long press (held >= 0.45s without moving): 2x speed boost while held
/// - Pinch: toggle fit vs fill video aspect ratio
/// - Screen Lock mode: blocks accidental palm touches while lying in bed
public struct PlayerGestureOverlay: View {
    @ObservedObject var session: PlaybackSessionStore
    @ObservedObject var preferences: PlayerUserPreferences
    @Binding var showControls: Bool
    public let isLocked: Bool
    public let onTapWhileLocked: () -> Void
    public let onEdgeSwipeBack: (() -> Void)?

    private let leftEdgeBackZoneWidth: CGFloat = 44

    private enum DragMode {
        case none
        case edgeSwipeBack
        case horizontalSeek
        case leftBrightness
        case rightVolume
    }

    @State private var dragMode: DragMode = .none
    @State private var edgeSwipeProgress: CGFloat = 0
    @State private var scrubStartSeconds: Double = 0
    @State private var scrubPreviewSeconds: Double = 0
    @State private var startBrightness: CGFloat = 0.5
    @State private var currentBrightnessHUD: Double? = nil
    @State private var startVolume: Float = 0.5
    @State private var currentVolumeHUD: Double? = nil

    @State private var longPressHoldTask: Task<Void, Never>? = nil
    @State private var didActivateLongPressBoost: Bool = false
    @State private var touchDownLocation: CGPoint? = nil

    private let boostHaptic = UIImpactFeedbackGenerator(style: .medium)

    public init(
        session: PlaybackSessionStore,
        preferences: PlayerUserPreferences,
        showControls: Binding<Bool>,
        isLocked: Bool = false,
        onTapWhileLocked: @escaping () -> Void = {},
        onEdgeSwipeBack: (() -> Void)? = nil
    ) {
        self.session = session
        self.preferences = preferences
        self._showControls = showControls
        self.isLocked = isLocked
        self.onTapWhileLocked = onTapWhileLocked
        self.onEdgeSwipeBack = onEdgeSwipeBack
    }

    public var body: some View {
        GeometryReader { geo in
            ZStack {
                if isLocked {
                    Color.clear
                        .contentShape(Rectangle())
                        .onTapGesture {
                            onTapWhileLocked()
                        }
                } else {
                    Color.clear
                        .contentShape(Rectangle())
                        .onTapGesture(count: 2) {
                            cancelPendingLongPress()
                            session.togglePlayPause()
                        }
                        .onTapGesture(count: 1) {
                            cancelPendingLongPress()
                            withAnimation(.easeInOut(duration: 0.2)) {
                                showControls.toggle()
                            }
                        }
                        .gesture(
                            DragGesture(minimumDistance: 0)
                                .onChanged { value in
                                    if touchDownLocation == nil {
                                        touchDownLocation = value.startLocation
                                        startLongPressCountdown()
                                    }

                                    let dx = abs(value.translation.width)
                                    let dy = abs(value.translation.height)

                                    if dx > 12 || dy > 12 {
                                        cancelPendingLongPress(keepActiveBoost: false)
                                    }

                                    guard !didActivateLongPressBoost else { return }

                                    if dragMode == .none && (dx > 14 || dy > 14) {
                                        if value.startLocation.x < leftEdgeBackZoneWidth {
                                            // MarcoMovie v0.8.12 inspired 44pt left-edge priority zone:
                                            // prevents brightness/seek drags from hijacking edge-back swipes.
                                            if value.translation.width > 14 && dx > dy {
                                                dragMode = .edgeSwipeBack
                                            }
                                        } else if dx > dy {
                                            dragMode = .horizontalSeek
                                            scrubStartSeconds = session.currentTime
                                        } else if value.startLocation.x < geo.size.width * 0.5 {
                                            dragMode = .leftBrightness
                                            startBrightness = activeScreen()?.brightness ?? 0.5
                                        } else {
                                            dragMode = .rightVolume
                                            startVolume = SystemVolumeHelper.shared.currentVolume
                                        }
                                    }

                                    switch dragMode {
                                    case .edgeSwipeBack:
                                        edgeSwipeProgress = min(max(value.translation.width / 88.0, 0), 1)

                                    case .horizontalSeek:
                                        let delta = Double(value.translation.width) * 0.45
                                        let maxDur = session.duration > 0 ? session.duration : (scrubStartSeconds + 600)
                                        scrubPreviewSeconds = min(max(0, scrubStartSeconds + delta), maxDur)
                                        session.seekScrubPreview(to: scrubPreviewSeconds)

                                    case .leftBrightness:
                                        let delta = -value.translation.height / max(geo.size.height * 0.72, 160)
                                        let next = min(max(startBrightness + delta, 0.02), 1.0)
                                        activeScreen()?.brightness = next
                                        currentBrightnessHUD = Double(next)

                                    case .rightVolume:
                                        let delta = Float(-value.translation.height / max(geo.size.height * 0.72, 160))
                                        let next = min(max(startVolume + delta, 0), 1)
                                        SystemVolumeHelper.shared.setVolume(next)
                                        currentVolumeHUD = Double(next)

                                    case .none:
                                        break
                                    }
                                }
                                .onEnded { value in
                                    touchDownLocation = nil
                                    cancelPendingLongPress(keepActiveBoost: false)
                                    if dragMode == .edgeSwipeBack {
                                        if value.translation.width > 72 && abs(value.translation.height) < 60 {
                                            boostHaptic.impactOccurred()
                                            onEdgeSwipeBack?()
                                        }
                                    } else if dragMode == .horizontalSeek {
                                        session.seek(to: scrubPreviewSeconds)
                                    }
                                    dragMode = .none
                                    edgeSwipeProgress = 0
                                    currentBrightnessHUD = nil
                                    currentVolumeHUD = nil
                                }
                        )
                        .simultaneousGesture(
                            MagnifyGesture()
                                .onEnded { value in
                                    cancelPendingLongPress(keepActiveBoost: false)
                                    if value.magnification > 1.12 {
                                        preferences.aspectPreference = .fill
                                        session.showToast("已切换：铺满画面")
                                    } else if value.magnification < 0.88 {
                                        preferences.aspectPreference = .fit
                                        session.showToast("已切换：原始比例")
                                    }
                                }
                        )
                }

                // Floating 2x speed boost badge
                if session.isTempSpeedBoost {
                    VStack {
                        HStack(spacing: 6) {
                            Image(systemName: "forward.fill")
                            Text("2.0x 长按加速中")
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(.ultraThinMaterial, in: Capsule())
                        .overlay(Capsule().strokeBorder(.orange.opacity(0.5), lineWidth: 0.8))
                        .padding(.top, 18)
                        Spacer()
                    }
                    .allowsHitTesting(false)
                }

                // Left-edge swipe-to-minimize visual affordance
                if dragMode == .edgeSwipeBack && edgeSwipeProgress > 0.1 {
                    HStack {
                        HStack(spacing: 4) {
                            Image(systemName: "chevron.left")
                                .font(.footnote.weight(.bold))
                            if edgeSwipeProgress >= 0.8 {
                                Text("松手缩为小窗")
                                    .font(.caption2.weight(.semibold))
                            }
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(Color.black.opacity(0.68), in: Capsule())
                        .overlay(Capsule().strokeBorder(Color.orange.opacity(edgeSwipeProgress >= 0.8 ? 0.85 : 0.35), lineWidth: 1))
                        .padding(.leading, 10 + edgeSwipeProgress * 14)
                        Spacer()
                    }
                    .allowsHitTesting(false)
                }

                // Floating live video thumbnail scrub preview window
                if dragMode == .horizontalSeek {
                    ScrubThumbnailPreviewView(
                        previewPlayer: session.scrubPreviewPlayer,
                        isPreviewReady: session.isScrubPreviewReady,
                        previewSeconds: scrubPreviewSeconds,
                        duration: session.duration,
                        deltaSeconds: scrubPreviewSeconds - scrubStartSeconds
                    )
                    .transition(.opacity)
                }

                // Floating Brightness HUD
                if let brightness = currentBrightnessHUD {
                    meterHUD(icon: "sun.max.fill", title: "亮度", value: brightness)
                }

                // Floating Volume HUD
                if let volume = currentVolumeHUD {
                    meterHUD(icon: volume < 0.02 ? "speaker.slash.fill" : "speaker.wave.2.fill", title: "音量", value: volume)
                }
            }
        }
        .onDisappear {
            cancelPendingLongPress(keepActiveBoost: false)
        }
    }

    private func meterHUD(icon: String, title: String, value: Double) -> some View {
        VStack(spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .foregroundStyle(.orange)
                Text("\(title) \(Int((value * 100).rounded()))%")
                    .font(.caption.monospacedDigit().weight(.semibold))
                    .foregroundStyle(.white)
            }
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.22)).frame(width: 136, height: 5)
                Capsule().fill(Color.orange.gradient).frame(width: max(4, 136 * value), height: 5)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(.white.opacity(0.18), lineWidth: 0.8))
        .allowsHitTesting(false)
    }

    private func activeScreen() -> UIScreen? {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first?.screen
    }

    private func startLongPressCountdown() {
        longPressHoldTask?.cancel()
        didActivateLongPressBoost = false
        boostHaptic.prepare()
        longPressHoldTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 450_000_000)
            guard !Task.isCancelled, touchDownLocation != nil, dragMode == .none else { return }
            didActivateLongPressBoost = true
            boostHaptic.impactOccurred()
            session.setTempSpeedBoost(true)
        }
    }

    private func cancelPendingLongPress(keepActiveBoost: Bool = false) {
        longPressHoldTask?.cancel()
        longPressHoldTask = nil
        if !keepActiveBoost && didActivateLongPressBoost {
            didActivateLongPressBoost = false
            session.setTempSpeedBoost(false)
        }
    }

    public static func formatTime(_ seconds: Double) -> String {
        guard seconds.isFinite && seconds >= 0 else { return "00:00" }
        let total = Int(seconds.rounded())
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, s)
        }
        return String(format: "%02d:%02d", m, s)
    }
}
