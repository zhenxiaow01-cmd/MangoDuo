import SwiftUI

/// Dedicated lower-half control surface rendered strictly BELOW the physical fold crease
/// when iPhone Duo is placed in Half-Folded Tabletop mode (hinge.status == .partiallyOpen).
public struct TabletopControlDeck: View {
    @ObservedObject var session: PlaybackSessionStore
    @ObservedObject var preferences: PlayerUserPreferences

    @State private var selectedSection: DeckSection = .controls
    @State private var isDraggingSlider: Bool = false
    @State private var sliderTime: Double = 0

    private enum DeckSection: String, CaseIterable {
        case controls = "操控台"
        case episodes = "选集"
        case comments = "弹幕与评论"
    }

    private let rates: [Double] = [0.75, 1.0, 1.25, 1.5, 2.0]

    public var body: some View {
        VStack(spacing: 0) {
            // Compact tabletop segmented header
            HStack(spacing: 12) {
                Label("半折悬停模式", systemImage: "laptopcomputer")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.orange)

                Picker("", selection: $selectedSection) {
                    ForEach(DeckSection.allCases, id: \.self) { sec in
                        Text(sec.rawValue).tag(sec)
                    }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 320)

                Spacer()

                Text(session.activeEngine.rawValue)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)

            Divider()

            switch selectedSection {
            case .controls:
                controlsDeckBody
            case .episodes:
                EpisodeGridPanel(session: session, compactGrid: true)
            case .comments:
                CommentListPanel(session: session)
            }
        }
        .background(Color(uiColor: .systemBackground))
    }

    private var controlsDeckBody: some View {
        VStack(spacing: 14) {
            // Precision timeline scrubber
            VStack(spacing: 6) {
                let effectiveDuration = max(session.duration, 1)
                let shownTime = isDraggingSlider ? sliderTime : session.currentTime

                Slider(
                    value: Binding(
                        get: { shownTime },
                        set: { newVal in
                            isDraggingSlider = true
                            sliderTime = newVal
                        }
                    ),
                    in: 0...effectiveDuration,
                    onEditingChanged: { editing in
                        if !editing {
                            session.seek(to: sliderTime)
                            isDraggingSlider = false
                        }
                    }
                )
                .tint(.orange)

                HStack {
                    Text(PlayerGestureOverlay.formatTime(shownTime))
                    Spacer()
                    Text(session.currentEpisode?.title ?? session.activeShow?.title ?? "")
                        .lineLimit(1)
                        .foregroundStyle(.primary)
                    Spacer()
                    Text(PlayerGestureOverlay.formatTime(session.duration))
                }
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
            }

            // Large thumb-friendly tabletop transport buttons
            HStack(spacing: 24) {
                Button { session.skip(by: -15) } label: {
                    Image(systemName: "gobackward.15")
                        .font(.title2)
                }

                Button { session.togglePlayPause() } label: {
                    Image(systemName: session.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                        .font(.system(size: 46))
                        .foregroundStyle(.orange)
                }

                Button { session.skip(by: 15) } label: {
                    Image(systemName: "goforward.15")
                        .font(.title2)
                }

                Button { session.playNextEpisode() } label: {
                    Image(systemName: "forward.end.fill")
                        .font(.title2)
                }
            }
            .buttonStyle(.plain)

            // Quick toggles: speed, danmaku, ambient light, PiP, engine switch
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    Menu {
                        ForEach(rates, id: \.self) { r in
                            Button("\(String(format: "%.2g", r))x") {
                                session.setPlaybackRate(r)
                            }
                        }
                    } label: {
                        deckPill(title: "\(String(format: "%.2g", session.playbackRate))x 倍速", icon: "speedometer")
                    }

                    Button {
                        preferences.danmakuEnabled.toggle()
                    } label: {
                        deckPill(
                            title: preferences.danmakuEnabled ? "弹幕开" : "弹幕关",
                            icon: preferences.danmakuEnabled ? "captions.bubble.fill" : "captions.bubble"
                        )
                    }

                    Button {
                        session.togglePictureInPicture()
                    } label: {
                        deckPill(title: "画中画", icon: "pip.enter")
                    }

                    Button {
                        session.toggleEngineManually()
                    } label: {
                        deckPill(title: "切引擎", icon: "arrow.triangle.2.circlepath")
                    }

                    Button {
                        preferences.aspectPreference = (preferences.aspectPreference == .fit) ? .fill : .fit
                    } label: {
                        deckPill(title: preferences.aspectPreference.rawValue, icon: "aspectratio")
                    }
                }
                .padding(.horizontal, 16)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func deckPill(title: String, icon: String) -> some View {
        Label(title, systemImage: icon)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(.ultraThinMaterial, in: Capsule())
    }
}
