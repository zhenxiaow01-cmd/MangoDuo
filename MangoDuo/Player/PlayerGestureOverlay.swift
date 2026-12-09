import SwiftUI

/// DouDuo-inspired video gesture layer:
/// - Single tap: toggle controls
/// - Double tap: play/pause
/// - Horizontal drag: scrub seek with floating preview
/// - Long press: 2x speed boost while held
/// - Pinch: toggle fit vs fill video aspect ratio
public struct PlayerGestureOverlay: View {
    @ObservedObject var session: PlaybackSessionStore
    @ObservedObject var preferences: PlayerUserPreferences
    @Binding var showControls: Bool

    @State private var isScrubbing: Bool = false
    @State private var scrubStartSeconds: Double = 0
    @State private var scrubPreviewSeconds: Double = 0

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
                    session.togglePlayPause()
                }
                .onTapGesture(count: 1) {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        showControls.toggle()
                    }
                }
                .onLongPressGesture(minimumDuration: 0.35, pressing: { pressing in
                    session.setTempSpeedBoost(pressing)
                }, perform: {})
                .gesture(
                    DragGesture(minimumDistance: 18)
                        .onChanged { value in
                            guard abs(value.translation.width) > abs(value.translation.height) else { return }
                            if !isScrubbing {
                                isScrubbing = true
                                scrubStartSeconds = session.currentTime
                            }
                            let delta = Double(value.translation.width) * 0.45
                            let maxDur = session.duration > 0 ? session.duration : (scrubStartSeconds + 600)
                            scrubPreviewSeconds = min(max(0, scrubStartSeconds + delta), maxDur)
                        }
                        .onEnded { _ in
                            if isScrubbing {
                                session.seek(to: scrubPreviewSeconds)
                                isScrubbing = false
                            }
                        }
                )
                .simultaneousGesture(
                    MagnifyGesture()
                        .onEnded { value in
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
                        Text("2.0x 加速播放中")
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(.ultraThinMaterial, in: Capsule())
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
