import SwiftUI
import UIKit

/// DouDuo-inspired video gesture layer:
/// - Single tap: toggle controls (NEVER triggers 2x speed!)
/// - Double tap: play/pause
/// - Horizontal drag: scrub seek with floating preview
/// - True long press (held >= 0.45s without dragging): 2x speed boost while held
/// - Pinch: toggle fit vs fill video aspect ratio
public struct PlayerGestureOverlay: View {
    @ObservedObject var session: PlaybackSessionStore
    @ObservedObject var preferences: PlayerUserPreferences
    @Binding var showControls: Bool

    @State private var isScrubbing: Bool = false
    @State private var scrubStartSeconds: Double = 0
    @State private var scrubPreviewSeconds: Double = 0
    @State private var longPressHoldTask: Task<Void, Never>? = nil
    @State private var didActivateLongPressBoost: Bool = false
    @State private var touchDownLocation: CGPoint? = nil

    private let boostHaptic = UIImpactFeedbackGenerator(style: .medium)

    public init(
        session: PlaybackSessionStore,
        preferences: PlayerUserPreferences,
        showControls: Binding<Bool>
    ) {
        self.session = session
        self.preferences = preferences
        self._showControls = showControls
    }

    public var body: some View {
        ZStack {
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

                            // If user moves finger more than 12pt before 0.45s, cancel long-press boost.
                            if dx > 12 || dy > 12 {
                                cancelPendingLongPress(keepActiveBoost: false)
                            }

                            // Horizontal scrub seek (only when not currently in long-press 2x boost).
                            if !didActivateLongPressBoost && dx > 18 && dx > dy {
                                if !isScrubbing {
                                    isScrubbing = true
                                    scrubStartSeconds = session.currentTime
                                }
                                let delta = Double(value.translation.width) * 0.45
                                let maxDur = session.duration > 0 ? session.duration : (scrubStartSeconds + 600)
                                scrubPreviewSeconds = min(max(0, scrubStartSeconds + delta), maxDur)
                            }
                        }
                        .onEnded { _ in
                            touchDownLocation = nil
                            cancelPendingLongPress(keepActiveBoost: false)
                            if isScrubbing {
                                session.seek(to: scrubPreviewSeconds)
                                isScrubbing = false
                            }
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

            // Floating speed boost badge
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

            // Floating scrub time preview badge
            if isScrubbing {
                VStack(spacing: 4) {
                    Text(Self.formatTime(scrubPreviewSeconds))
                        .font(.title3.monospacedDigit().weight(.bold))
                        .foregroundStyle(.white)
                    if session.duration > 0 {
                        Text("/ \(Self.formatTime(session.duration))")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.white.opacity(0.75))
                    }
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 10)
                .background(.black.opacity(0.72), in: RoundedRectangle(cornerRadius: 12))
                .allowsHitTesting(false)
            }
        }
        .onDisappear {
            cancelPendingLongPress(keepActiveBoost: false)
        }
    }

    private func startLongPressCountdown() {
        longPressHoldTask?.cancel()
        didActivateLongPressBoost = false
        boostHaptic.prepare()
        longPressHoldTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 450_000_000)
            guard !Task.isCancelled, touchDownLocation != nil, !isScrubbing else { return }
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
