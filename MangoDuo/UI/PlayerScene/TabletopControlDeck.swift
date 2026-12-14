import SwiftUI
import UIKit

/// Premium OLED-friendly lower-half tabletop control surface rendered strictly BELOW
/// iPhone Duo's physical horizontal fold crease when `hinge.status == .partiallyOpen`.
/// Separates the upper gesture trackpad from the lower tap-to-seek bar to eliminate gesture conflicts,
/// displays real-time scrub thumbnail previews, and includes Sleep Timer & Mute controls.
public struct TabletopControlDeck: View {
    @ObservedObject var session: PlaybackSessionStore
    @ObservedObject var preferences: PlayerUserPreferences

    @State private var selectedSection: DeckSection = .controls
    @State private var isTrackpadScrubbing: Bool = false
    @State private var scrubBaseTime: Double = 0
    @State private var scrubTargetTime: Double = 0
    @State private var lastHapticStep: Int = 0
    @State private var jumpFeedbackText: String? = nil

    private enum DeckSection: String, CaseIterable {
        case controls = "触控台"
        case episodes = "选集"
        case comments = "弹幕评论"
    }

    private let rates: [Double] = [0.75, 1.0, 1.25, 1.5, 2.0]
    private let selectionHaptic = UISelectionFeedbackGenerator()
    private let impactHaptic = UIImpactFeedbackGenerator(style: .light)

    public var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                HStack(spacing: 5) {
                    Circle()
                        .fill(Color.orange)
                        .frame(width: 7, height: 7)
                    Text("半折影院台")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.9))
                }

                Picker("", selection: $selectedSection) {
                    ForEach(DeckSection.allCases, id: \.self) { sec in
                        Text(sec.rawValue).tag(sec)
                    }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 300)

                Spacer()

                if let q = session.selectedStream?.qualityName {
                    Text(q)
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.orange)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(.white.opacity(0.1), in: Capsule())
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 8)

            Divider().overlay(Color.white.opacity(0.1))

            switch selectedSection {
            case .controls:
                controlsDeckBody
            case .episodes:
                EpisodeGridPanel(session: session, layoutStyle: .tabletopCompact)
            case .comments:
                CommentListPanel(session: session)
            }
        }
        .background(Color(red: 0.04, green: 0.04, blue: 0.05))
        .preferredColorScheme(.dark)
    }

    private var controlsDeckBody: some View {
        let shownTime = isTrackpadScrubbing ? scrubTargetTime : session.currentTime

        return VStack(spacing: 8) {
            // Left: dedicated gesture trackpad + isolated seek bar below; Right: tactile transport cluster
            HStack(spacing: 14) {
                VStack(spacing: 8) {
                    trackpadSurface
                        .frame(maxWidth: .infinity, maxHeight: .infinity)

                    // Isolated tap-anywhere-to-seek bar outside the trackpad DragGesture (zero conflict!)
                    VStack(spacing: 2) {
                        TapSeekProgressBar(
                            currentTime: shownTime,
                            duration: session.duration,
                            trackHeight: 6,
                            onScrubbingChanged: { scrubbing, preview in
                                isTrackpadScrubbing = scrubbing
                                if scrubbing {
                                    scrubBaseTime = session.currentTime
                                    scrubTargetTime = preview
                                    session.seekScrubPreview(to: preview)
                                }
                            },
                            onCommitSeek: { target in
                                session.seek(to: target)
                            }
                        )
                        HStack {
                            Text(PlayerGestureOverlay.formatTime(shownTime))
                            Spacer()
                            Text(PlayerGestureOverlay.formatTime(session.duration))
                        }
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.white.opacity(0.65))
                    }
                    .padding(.horizontal, 6)
                }

                VStack(spacing: 10) {
                    Button {
                        impactHaptic.impactOccurred()
                        session.togglePlayPause()
                    } label: {
                        Image(systemName: session.isPlaying ? "pause.fill" : "play.fill")
                            .font(.title2.weight(.bold))
                            .foregroundStyle(.black)
                            .frame(width: 60, height: 60)
                            .background(Color.orange.gradient, in: Circle())
                    }
                    .buttonStyle(.plain)

                    HStack(spacing: 8) {
                        Button {
                            triggerJump(-15)
                        } label: {
                            Image(systemName: "gobackward.15")
                                .font(.callout.weight(.semibold))
                                .foregroundStyle(.white)
                                .frame(width: 44, height: 36)
                                .background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 10))
                        }
                        .buttonStyle(.plain)

                        Button {
                            triggerJump(15)
                        } label: {
                            Image(systemName: "goforward.15")
                                .font(.callout.weight(.semibold))
                                .foregroundStyle(.white)
                                .frame(width: 44, height: 36)
                                .background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 10))
                        }
                        .buttonStyle(.plain)
                    }

                    Button {
                        impactHaptic.impactOccurred()
                        session.playNextEpisode()
                    } label: {
                        Label("下一集", systemImage: "forward.end.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white)
                            .frame(width: 96, height: 32)
                            .background(.white.opacity(0.1), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
                .padding(.trailing, 4)
            }
            .frame(maxHeight: .infinity)

            // Bottom quick-action Liquid Glass pills
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    qualityMenuPill
                    speedMenuPill
                    sleepTimerMenuPill

                    Button {
                        impactHaptic.impactOccurred()
                        session.toggleMute()
                    } label: {
                        deckPill(
                            title: session.isMuted ? "已静音" : "静音",
                            icon: session.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill",
                            highlighted: session.isMuted
                        )
                    }

                    Button {
                        impactHaptic.impactOccurred()
                        preferences.danmakuEnabled.toggle()
                    } label: {
                        deckPill(
                            title: preferences.danmakuEnabled ? "弹幕开" : "弹幕关",
                            icon: preferences.danmakuEnabled ? "captions.bubble.fill" : "captions.bubble",
                            highlighted: preferences.danmakuEnabled
                        )
                    }

                    Menu {
                        ForEach(AmbientLightLevel.allCases) { level in
                            Button(level.rawValue) {
                                preferences.ambientLight = level
                            }
                        }
                    } label: {
                        deckPill(title: "环境光·\(preferences.ambientLight.rawValue)", icon: "sun.max.fill")
                    }

                    Button {
                        impactHaptic.impactOccurred()
                        session.togglePictureInPicture()
                    } label: {
                        deckPill(title: "画中画", icon: "pip.enter")
                    }

                    Button {
                        impactHaptic.impactOccurred()
                        preferences.aspectPreference = (preferences.aspectPreference == .fit) ? .fill : .fit
                    } label: {
                        deckPill(title: preferences.aspectPreference.rawValue, icon: "aspectratio")
                    }

                    Button {
                        impactHaptic.impactOccurred()
                        session.toggleEngineManually()
                    } label: {
                        deckPill(title: "切引擎", icon: "arrow.triangle.2.circlepath")
                    }
                }
                .padding(.horizontal, 18)
            }
            .padding(.bottom, 10)
        }
        .padding(.top, 10)
        .padding(.horizontal, 16)
    }

    private var trackpadSurface: some View {
        GeometryReader { geo in
            ZStack {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(Color.white.opacity(0.06))
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .strokeBorder(
                                isTrackpadScrubbing ? Color.orange.opacity(0.65) : Color.white.opacity(0.12),
                                lineWidth: 1
                            )
                    )

                if isTrackpadScrubbing {
                    ScrubThumbnailPreviewView(
                        previewPlayer: session.scrubPreviewPlayer,
                        isPreviewReady: session.isScrubPreviewReady,
                        previewSeconds: scrubTargetTime,
                        duration: session.duration,
                        deltaSeconds: scrubTargetTime - scrubBaseTime
                    )
                } else if let feedback = jumpFeedbackText {
                    Text(feedback)
                        .font(.headline.weight(.bold))
                        .foregroundStyle(.orange)
                } else {
                    VStack(spacing: 6) {
                        Text(session.currentEpisode?.displayTitle ?? session.activeShow?.title ?? "触控板")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white.opacity(0.92))
                            .lineLimit(1)
                            .padding(.horizontal, 14)

                        Text("左右滑动看小窗预览 · 双击两侧 ±15秒 · 双击中间暂停")
                            .font(.caption2)
                            .foregroundStyle(.white.opacity(0.45))
                    }
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .gesture(
                DragGesture(minimumDistance: 6)
                    .onChanged { value in
                        if !isTrackpadScrubbing {
                            isTrackpadScrubbing = true
                            scrubBaseTime = session.currentTime
                            lastHapticStep = 0
                            selectionHaptic.prepare()
                        }
                        let delta = Double(value.translation.width) * 0.42
                        let maxDur = session.duration > 0 ? session.duration : (scrubBaseTime + 600)
                        scrubTargetTime = min(max(0, scrubBaseTime + delta), maxDur)
                        session.seekScrubPreview(to: scrubTargetTime)
                        let step = Int(scrubTargetTime / 5.0)
                        if step != lastHapticStep {
                            lastHapticStep = step
                            selectionHaptic.selectionChanged()
                        }
                    }
                    .onEnded { _ in
                        if isTrackpadScrubbing {
                            session.seek(to: scrubTargetTime)
                            impactHaptic.impactOccurred()
                            isTrackpadScrubbing = false
                        }
                    }
            )
            .onTapGesture(count: 2) { location in
                let third = geo.size.width / 3
                if location.x < third {
                    triggerJump(-15)
                } else if location.x > third * 2 {
                    triggerJump(15)
                } else {
                    impactHaptic.impactOccurred()
                    session.togglePlayPause()
                }
            }
        }
    }

    private var qualityMenuPill: some View {
        Menu {
            if let streams = session.resolvedPlayback?.streams, !streams.isEmpty {
                ForEach(streams) { s in
                    Button {
                        session.switchQuality(s)
                    } label: {
                        let suffix = s.isVIPLocked ? " (需VIP)" : (session.selectedStream?.id == s.id ? " ✓" : "")
                        Text("\(s.qualityName)\(suffix)")
                    }
                }
            } else {
                Text("当前使用兼容模式")
            }
        } label: {
            deckPill(title: session.selectedStream?.qualityName ?? "清晰度", icon: "sparkles.tv", highlighted: true)
        }
    }

    private var speedMenuPill: some View {
        Menu {
            ForEach(rates, id: \.self) { r in
                Button("\(String(format: "%.2g", r))x") {
                    session.setPlaybackRate(r)
                }
            }
        } label: {
            deckPill(title: "\(String(format: "%.2g", session.playbackRate))x", icon: "speedometer")
        }
    }

    private var sleepTimerMenuPill: some View {
        Menu {
            ForEach(SleepTimerOption.allOptions, id: \.self) { opt in
                Button {
                    session.setSleepTimer(opt)
                } label: {
                    Text(session.sleepTimerOption == opt ? "\(opt.title) ✓" : opt.title)
                }
            }
        } label: {
            let label: String = {
                if let sec = session.sleepTimerRemainingSeconds {
                    return "定时 \(sec / 60):\(String(format: "%02d", sec % 60))"
                }
                return session.sleepTimerOption == .off ? "睡眠定时" : session.sleepTimerOption.title
            }()
            deckPill(title: label, icon: "moon.zzz.fill", highlighted: session.sleepTimerOption != .off)
        }
    }

    private func triggerJump(_ delta: Double) {
        impactHaptic.impactOccurred()
        session.skip(by: delta)
        let label = delta > 0 ? "快进 +\(Int(delta))秒" : "快退 \(Int(delta))秒"
        jumpFeedbackText = label
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 900_000_000)
            if jumpFeedbackText == label {
                jumpFeedbackText = nil
            }
        }
    }

    private func deckPill(title: String, icon: String, highlighted: Bool = false) -> some View {
        Label(title, systemImage: icon)
            .font(.caption.weight(.semibold))
            .foregroundStyle(highlighted ? .orange : .white)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(
                highlighted ? Color.orange.opacity(0.18) : Color.white.opacity(0.1),
                in: Capsule()
            )
            .overlay(
                Capsule()
                    .strokeBorder(highlighted ? Color.orange.opacity(0.45) : Color.white.opacity(0.12), lineWidth: 0.8)
            )
    }
}
