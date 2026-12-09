import SwiftUI

/// Master iPhone Duo adaptive player scene:
/// - Unfolded Landscape: Left ~66% Cinema Player + Right ~34% Liquid Glass Episodes/Comments/Settings Panel
/// - Half-Folded Tabletop: Top Cinema Player strictly above crease + Bottom TabletopControlDeck below crease
/// - Half-Folded Book: Left Cinema Player + Right Panel separated by vertical crease
/// - Unfolded Portrait / Outer Compact: Top 16:9 Player + Bottom Panel; folding mid-video keeps playback alive
public struct DuoPlayerSceneView: View {
    public let layout: DuoResolvedLayout
    @ObservedObject var postureStore: DuoPostureStore
    @ObservedObject var session: PlaybackSessionStore
    @ObservedObject var preferences: PlayerUserPreferences
    @ObservedObject var dataService: MGTVDataService

    @State private var showControls: Bool = true
    @State private var isFullScreenExpanded: Bool = false
    @State private var selectedPanelTab: SidePanelTab = .episodes

    private enum SidePanelTab: String, CaseIterable {
        case episodes = "选集"
        case comments = "评论与弹幕"
        case info = "清晰度与信息"
    }

    public var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            DuoAdaptiveSplitContainer(
                layout: layout,
                isFullScreen: isFullScreenExpanded || session.isCleanScreen
            ) {
                videoStageView
            } secondary: {
                secondaryPaneView
            }
        }
        .ignoresSafeArea(edges: isFullScreenExpanded || session.isCleanScreen ? .all : [.top])
    }

    private var videoStageView: some View {
        ZStack {
            AmbientLightView(color: session.ambientColor, level: preferences.ambientLight)

            // Dual-engine video surface
            Group {
                switch session.activeEngine {
                case .nativeAVPlayer:
                    NativeAVPlayerView(
                        player: session.avPlayer,
                        aspectPreference: preferences.aspectPreference,
                        onPiPControllerReady: { pip in
                            session.registerPiPController(pip)
                        }
                    )
                case .webKitFallback:
                    CleanWebKitPlayerView(
                        controller: session.webPlayerController,
                        aspectPreference: preferences.aspectPreference
                    )
                }
            }

            // 120Hz SwiftUI Canvas Danmaku Layer (hidden in clean-screen mode)
            if !session.isCleanScreen {
                DanmakuCanvasView(
                    items: session.danmakuItems,
                    currentTime: session.currentTime,
                    isEnabled: preferences.danmakuEnabled,
                    fontSize: preferences.danmakuFontSize,
                    opacity: preferences.danmakuOpacity,
                    areaFraction: preferences.danmakuAreaFraction
                )
            }

            // Gesture overlay (active for native AVPlayer; in WebKit fallback keep touch pass-through except top chrome)
            if session.activeEngine == .nativeAVPlayer {
                PlayerGestureOverlay(
                    session: session,
                    preferences: preferences,
                    showControls: $showControls
                )
            }

            // Clean screen minimal exit button (DouDuo style)
            if session.isCleanScreen {
                VStack {
                    HStack {
                        Spacer()
                        Button {
                            withAnimation { session.isCleanScreen = false }
                        } label: {
                            Image(systemName: "eye")
                                .font(.callout.weight(.semibold))
                                .foregroundStyle(.white)
                                .padding(10)
                                .background(.ultraThinMaterial, in: Circle())
                        }
                        .padding(.top, max(layout.topOcclusionInset + 8, 16))
                        .padding(.trailing, 16)
                    }
                    Spacer()
                }
            } else if showControls || session.activeEngine == .webKitFallback {
                playerChromeOverlay
            }

            if session.isBuffering {
                ProgressView()
                    .progressViewStyle(.circular)
                    .tint(.orange)
                    .scaleEffect(1.2)
            }

            if let toast = session.statusToast {
                VStack {
                    Spacer()
                    Text(toast)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(.black.opacity(0.75), in: Capsule())
                        .padding(.bottom, 54)
                }
                .allowsHitTesting(false)
            }
        }
    }

    private var playerChromeOverlay: some View {
        VStack(spacing: 0) {
            // Top bar avoiding inner camera occlusion
            HStack(spacing: 12) {
                Button {
                    session.dismissPlayer(keepAudioInBackground: preferences.backgroundAudioEnabled)
                } label: {
                    Image(systemName: "chevron.backward")
                        .font(.headline)
                        .foregroundStyle(.white)
                        .padding(8)
                        .background(.black.opacity(0.45), in: Circle())
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(session.activeShow?.title ?? "芒多")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    if let ep = session.currentEpisode {
                        let qualitySuffix = session.selectedStream.map { " · \($0.qualityName)" } ?? ""
                        Text("\(ep.displayTitle)\(qualitySuffix) · \(session.activeEngine.rawValue)")
                            .font(.caption2)
                            .foregroundStyle(.white.opacity(0.82))
                            .lineLimit(1)
                    }
                }

                Spacer()

                if session.activeEngine == .nativeAVPlayer {
                    AirPlayRoutePickerButton()
                        .frame(width: 28, height: 28)

                    Button {
                        session.togglePictureInPicture()
                    } label: {
                        Image(systemName: "pip.enter")
                            .foregroundStyle(.white)
                            .padding(7)
                            .background(.black.opacity(0.45), in: Circle())
                    }
                }

                Button {
                    withAnimation { session.isCleanScreen.toggle() }
                } label: {
                    Image(systemName: "eye.slash")
                        .foregroundStyle(.white)
                        .padding(7)
                        .background(.black.opacity(0.45), in: Circle())
                }

                Button {
                    withAnimation(.spring(duration: 0.25)) {
                        isFullScreenExpanded.toggle()
                    }
                } label: {
                    Image(systemName: isFullScreenExpanded ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                        .foregroundStyle(.white)
                        .padding(7)
                        .background(.black.opacity(0.45), in: Circle())
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, max(layout.topOcclusionInset + 8, 12))
            .padding(.bottom, 10)
            .background(
                LinearGradient(colors: [.black.opacity(0.72), .clear], startPoint: .top, endPoint: .bottom)
            )

            Spacer()

            // In half-fold tabletop mode, transport controls live cleanly on the lower deck below the crease!
            if !layout.posture.isHalfFolded && session.activeEngine == .nativeAVPlayer {
                VStack(spacing: 6) {
                    Slider(
                        value: Binding(
                            get: { session.currentTime },
                            set: { session.seek(to: $0) }
                        ),
                        in: 0...max(session.duration, 1)
                    )
                    .tint(.orange)

                    HStack(spacing: 16) {
                        Button { session.togglePlayPause() } label: {
                            Image(systemName: session.isPlaying ? "pause.fill" : "play.fill")
                                .font(.title3)
                                .foregroundStyle(.white)
                        }

                        Button { session.playNextEpisode() } label: {
                            Image(systemName: "forward.end.fill")
                                .font(.callout)
                                .foregroundStyle(.white)
                        }

                        Text("\(PlayerGestureOverlay.formatTime(session.currentTime)) / \(PlayerGestureOverlay.formatTime(session.duration))")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.white.opacity(0.9))

                        Spacer()

                        Menu {
                            ForEach([0.75, 1.0, 1.25, 1.5, 2.0], id: \.self) { r in
                                Button("\(String(format: "%.2g", r))x") {
                                    session.setPlaybackRate(r)
                                }
                            }
                        } label: {
                            Text("\(String(format: "%.2g", session.playbackRate))x")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(.white.opacity(0.2), in: Capsule())
                        }

                        Button {
                            preferences.danmakuEnabled.toggle()
                        } label: {
                            Text(preferences.danmakuEnabled ? "弹开" : "弹关")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(preferences.danmakuEnabled ? .orange : .white.opacity(0.7))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(.white.opacity(0.18), in: Capsule())
                        }
                    }
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 12)
                .padding(.top, 16)
                .background(
                    LinearGradient(colors: [.clear, .black.opacity(0.78)], startPoint: .top, endPoint: .bottom)
                )
            }
        }
    }

    @ViewBuilder
    private var secondaryPaneView: some View {
        switch layout.posture {
        case .halfFoldTabletop:
            TabletopControlDeck(session: session, preferences: preferences)
        default:
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    Picker("", selection: $selectedPanelTab) {
                        ForEach(SidePanelTab.allCases, id: \.self) { tab in
                            Text(tab.rawValue).tag(tab)
                        }
                    }
                    .pickerStyle(.segmented)

                    if let show = session.activeShow {
                        let favored = dataService.isFavorite(show)
                        Button {
                            dataService.toggleFavorite(show)
                            session.showToast(favored ? "已取消追剧收藏" : "已加入追剧收藏")
                        } label: {
                            Image(systemName: favored ? "bookmark.fill" : "bookmark")
                                .foregroundStyle(favored ? .orange : .primary)
                                .padding(8)
                                .background(.ultraThinMaterial, in: Circle())
                        }
                    }
                }
                .padding(.top, 12)
                .padding(.bottom, 12)
                .padding(.leading, 12)
                .padding(.trailing, layout.posture == .innerLandscapeSplit ? 70 : 12)

                Divider()

                switch selectedPanelTab {
                case .episodes:
                    EpisodeGridPanel(session: session, compactGrid: layout.posture == .innerLandscapeSplit)
                        .padding(.trailing, layout.posture == .innerLandscapeSplit ? 58 : 0)
                case .comments:
                    CommentListPanel(session: session)
                        .padding(.trailing, layout.posture == .innerLandscapeSplit ? 58 : 0)
                case .info:
                    streamAndInfoPanel
                        .padding(.trailing, layout.posture == .innerLandscapeSplit ? 58 : 0)
                }
            }
            .background(Color(uiColor: .systemBackground))
        }
    }

    private var streamAndInfoPanel: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let show = session.activeShow {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(show.title)
                            .font(.title3.weight(.bold))
                        if !show.subtitle.isEmpty {
                            Text(show.subtitle)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("清晰度选择")
                        .font(.headline)

                    if let streams = session.resolvedPlayback?.streams, !streams.isEmpty {
                        ForEach(streams) { stream in
                            let selected = session.selectedStream?.id == stream.id
                            Button {
                                if stream.isVIPLocked {
                                    session.showToast("该清晰度需先在「设置」中登录芒果 VIP 账号")
                                } else {
                                    session.switchQuality(stream)
                                }
                            } label: {
                                HStack {
                                    Text(stream.qualityName)
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(stream.isVIPLocked ? .secondary : .primary)
                                    if stream.isVIPLocked {
                                        Text("需 VIP")
                                            .font(.caption2.weight(.bold))
                                            .foregroundStyle(.black)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(Color.yellow, in: Capsule())
                                    } else if stream.isDRM {
                                        Text("DRM")
                                            .font(.caption2.weight(.bold))
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(.orange.opacity(0.2), in: Capsule())
                                    }
                                    Spacer()
                                    if selected {
                                        Image(systemName: "checkmark.circle.fill")
                                            .foregroundStyle(.orange)
                                    }
                                }
                                .padding(12)
                                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 10))
                            }
                            .buttonStyle(.plain)
                        }
                    } else {
                        Text("当前通过 WebKit 兼容引擎直播官网播放器，可在视频画面内直接切换清晰度。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("播放引擎与折叠屏状态")
                        .font(.headline)

                    Button {
                        session.toggleEngineManually()
                    } label: {
                        HStack {
                            Label("当前引擎：\(session.activeEngine.rawValue)", systemImage: "cpu")
                            Spacer()
                            Text("切换")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(.orange)
                        }
                        .padding(12)
                        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 10))
                    }
                    .buttonStyle(.plain)

                    Text("当前姿态：\(layout.posture.displayName) · 铰链：\(postureStore.hingeStatusLabel)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(14)
        }
    }
}
