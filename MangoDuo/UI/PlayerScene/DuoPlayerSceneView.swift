import SwiftUI
import UIKit

/// Master iPhone Duo adaptive player scene:
/// - Unfolded Landscape: Left ~62% Cinema Player + Right ~38% Liquid Glass Panel (with trailing Duo status ring clearance)
/// - Half-Folded Tabletop: Top Cinema Player strictly above crease + Bottom OLED TabletopControlDeck below crease
/// - Half-Folded Book: Left Cinema Player + Right Panel separated by vertical crease
/// - Unfolded Portrait / Outer Compact: Top 16:9 Player + Bottom thumb-friendly panel; supports minimizing to MiniPlayer
public struct DuoPlayerSceneView: View {
    public let layout: DuoResolvedLayout
    @ObservedObject var postureStore: DuoPostureStore
    @ObservedObject var session: PlaybackSessionStore
    @ObservedObject var preferences: PlayerUserPreferences
    @ObservedObject var dataService: MGTVDataService

    @State private var showControls: Bool = true
    @State private var isFullScreenExpanded: Bool = false
    @State private var isGestureLocked: Bool = false
    @State private var showUnlockHint: Bool = false
    @State private var selectedPanelTab: SidePanelTab = .episodes
    @State private var autoHideTask: Task<Void, Never>? = nil
    @State private var unlockHintTask: Task<Void, Never>? = nil
    @State private var isDraggingSlider: Bool = false
    @State private var sliderPreviewTime: Double = 0

    private enum SidePanelTab: String, CaseIterable {
        case episodes = "选集"
        case comments = "评论弹幕"
        case info = "画质详情"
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
        .onAppear { scheduleControlsAutoHide() }
        .onChange(of: showControls) { _, visible in
            if visible { scheduleControlsAutoHide() }
        }
    }

    private func scheduleControlsAutoHide() {
        autoHideTask?.cancel()
        guard session.activeEngine == .nativeAVPlayer, showControls else { return }
        autoHideTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 4_200_000_000)
            guard !Task.isCancelled, session.isPlaying else { return }
            withAnimation(.easeInOut(duration: 0.25)) {
                showControls = false
            }
        }
    }

    private func revealUnlockHintBriefly() {
        unlockHintTask?.cancel()
        withAnimation(.easeInOut(duration: 0.18)) {
            showUnlockHint = true
        }
        unlockHintTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_600_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 0.22)) {
                showUnlockHint = false
            }
        }
    }

    private var videoStageView: some View {
        ZStack {
            AmbientLightView(color: session.ambientColor, level: preferences.ambientLight)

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

            if !session.isCleanScreen {
                DanmakuCanvasView(
                    items: session.danmakuItems,
                    avPlayer: session.avPlayer,
                    isUsingNativePlayer: session.activeEngine == .nativeAVPlayer,
                    fallbackTime: session.currentTime,
                    isPlaying: session.isPlaying,
                    playbackRate: session.playbackRate,
                    isEnabled: preferences.danmakuEnabled,
                    fontSize: preferences.danmakuFontSize,
                    opacity: preferences.danmakuOpacity,
                    areaFraction: preferences.danmakuAreaFraction
                )
            }

            if session.activeEngine == .nativeAVPlayer {
                PlayerGestureOverlay(
                    session: session,
                    preferences: preferences,
                    showControls: $showControls,
                    isLocked: isGestureLocked,
                    onTapWhileLocked: {
                        revealUnlockHintBriefly()
                    },
                    onEdgeSwipeBack: {
                        session.minimizeToMiniPlayer()
                    }
                )
            }

            // Locked screen anti-mistouch pill (double-tap to unlock)
            if isGestureLocked {
                if showUnlockHint {
                    VStack {
                        Spacer()
                        HStack {
                            Label("已锁定防误触 · 双击解锁", systemImage: "lock.fill")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 9)
                                .background(.ultraThinMaterial, in: Capsule())
                                .overlay(Capsule().strokeBorder(.orange.opacity(0.6), lineWidth: 1))
                                .onTapGesture(count: 2) {
                                    withAnimation(.easeInOut(duration: 0.2)) {
                                        isGestureLocked = false
                                        showControls = true
                                    }
                                    session.showToast("已解除屏幕锁定")
                                }
                            Spacer()
                        }
                        .padding(.leading, 18)
                        Spacer()
                    }
                    .transition(.opacity)
                }
            } else if session.isCleanScreen {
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
                                .background(Color.black.opacity(0.52), in: Circle())
                                .overlay(Circle().strokeBorder(.white.opacity(0.22), lineWidth: 0.8))
                        }
                        .padding(.top, max(layout.topOcclusionInset + 8, 16))
                        .padding(.trailing, isFullScreenExpanded ? 74 : 16)
                    }
                    Spacer()
                }
            }

            // MarcoMovie v0.8.12 inspired zero-drop HUD:
            // Keep chrome mounted and toggle opacity + hit-testing without rebuilding the control tree
            // or spawning 10+ nested real-time backdrop blur layers on every tap.
            let isChromeVisible = !isGestureLocked && !session.isCleanScreen && (showControls || session.activeEngine == .webKitFallback)
            playerChromeOverlay(isVisible: isChromeVisible)
                .opacity(isChromeVisible ? 1 : 0)
                .allowsHitTesting(isChromeVisible)
                .animation(.easeInOut(duration: 0.2), value: isChromeVisible)

            // Netflix-style "跳过片头" floating glass pill
            if !isGestureLocked && !session.isCleanScreen && session.showSkipIntroPill && session.activeEngine == .nativeAVPlayer {
                VStack {
                    Spacer()
                    HStack {
                        Spacer()
                        Button {
                            session.skipIntroNow()
                        } label: {
                            HStack(spacing: 6) {
                                Text("跳过片头")
                                Image(systemName: "forward.end.fill")
                            }
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(.black)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 9)
                            .background(.white.opacity(0.95), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .shadow(color: .black.opacity(0.45), radius: 8, x: 0, y: 3)
                        }
                        .buttonStyle(.plain)
                        .padding(.trailing, (isFullScreenExpanded && layout.posture == .innerLandscapeSplit) ? 80 : 18)
                        .padding(.bottom, showControls && !layout.posture.isHalfFolded ? 84 : 24)
                    }
                }
                .transition(.move(edge: .trailing).combined(with: .opacity))
            }

            // Netflix-style "下一集即将播放" countdown card
            if !isGestureLocked,
               let countdown = session.nextEpisodeCountdown,
               let nextEp = session.nextPlayableEpisode {
                VStack {
                    Spacer()
                    HStack {
                        Spacer()
                        VStack(alignment: .leading, spacing: 10) {
                            Text("即将播放下一集")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.white.opacity(0.75))
                            Text("\(nextEp.indexLabel) \(nextEp.subTitle)")
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(.white)
                                .lineLimit(2)

                            HStack(spacing: 10) {
                                Button {
                                    session.playNextEpisode()
                                } label: {
                                    Label("立即播放 (\(countdown)s)", systemImage: "play.fill")
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(.black)
                                        .padding(.horizontal, 14)
                                        .padding(.vertical, 8)
                                        .background(.white, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                }
                                .buttonStyle(.plain)

                                Button {
                                    session.cancelNextEpisodeCountdown()
                                } label: {
                                    Text("取消")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 8)
                                        .background(.white.opacity(0.18), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(14)
                        .frame(maxWidth: 270, alignment: .leading)
                        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .strokeBorder(.white.opacity(0.22), lineWidth: 0.9)
                        )
                        .shadow(color: .black.opacity(0.5), radius: 14, x: 0, y: 6)
                        .padding(.trailing, (isFullScreenExpanded && layout.posture == .innerLandscapeSplit) ? 80 : 18)
                        .padding(.bottom, showControls && !layout.posture.isHalfFolded ? 84 : 24)
                    }
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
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
                        .background(.ultraThinMaterial, in: Capsule())
                        .overlay(Capsule().strokeBorder(.white.opacity(0.16), lineWidth: 0.8))
                        .padding(.bottom, 58)
                }
                .allowsHitTesting(false)
            }
        }
    }

    private func playerChromeOverlay(isVisible: Bool) -> some View {
        let topTrailingPadding: CGFloat = (isFullScreenExpanded && layout.posture == .innerLandscapeSplit) ? 74 : 14
        let isTencent = session.activeShow?.platform == .tencent
        let accentColor: Color = isTencent ? Color(red: 0.12, green: 0.78, blue: 0.96) : Color.orange

        return ZStack {
            // Large centered transport cluster when HUD is visible (effortless thumb tap in full-screen!)
            if isVisible && !layout.posture.isHalfFolded && session.activeEngine == .nativeAVPlayer && !session.isBuffering {
                HStack(spacing: isFullScreenExpanded ? 44 : 28) {
                    Button {
                        session.skip(by: -15)
                        scheduleControlsAutoHide()
                    } label: {
                        Image(systemName: "gobackward.15")
                            .font(.system(size: isFullScreenExpanded ? 24 : 20, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: isFullScreenExpanded ? 56 : 48, height: isFullScreenExpanded ? 56 : 48)
                            .background(Color.black.opacity(0.50), in: Circle())
                            .overlay(Circle().strokeBorder(.white.opacity(0.22), lineWidth: 0.9))
                    }
                    .buttonStyle(.plain)

                    Button {
                        session.togglePlayPause()
                        scheduleControlsAutoHide()
                    } label: {
                        Image(systemName: session.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: isFullScreenExpanded ? 32 : 26, weight: .bold))
                            .foregroundStyle(.white)
                            .offset(x: session.isPlaying ? 0 : 2)
                            .frame(width: isFullScreenExpanded ? 74 : 62, height: isFullScreenExpanded ? 74 : 62)
                            .background(
                                LinearGradient(
                                    colors: [accentColor.opacity(0.92), Color.black.opacity(0.70)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                in: Circle()
                            )
                            .overlay(Circle().strokeBorder(.white.opacity(0.32), lineWidth: 1.2))
                            .shadow(color: .black.opacity(0.45), radius: 12, x: 0, y: 4)
                    }
                    .buttonStyle(.plain)

                    Button {
                        session.skip(by: 15)
                        scheduleControlsAutoHide()
                    } label: {
                        Image(systemName: "goforward.15")
                            .font(.system(size: isFullScreenExpanded ? 24 : 20, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: isFullScreenExpanded ? 56 : 48, height: isFullScreenExpanded ? 56 : 48)
                            .background(Color.black.opacity(0.50), in: Circle())
                            .overlay(Circle().strokeBorder(.white.opacity(0.22), lineWidth: 0.9))
                    }
                    .buttonStyle(.plain)
                }
            }

            VStack(spacing: 0) {
                // Enlarged Apple-HIG 40-42pt top bar buttons
                HStack(spacing: 10) {
                    Button {
                        session.minimizeToMiniPlayer()
                    } label: {
                        lightweightIconButton("chevron.down")
                    }

                    Button {
                        session.dismissPlayer(keepAudioInBackground: preferences.backgroundAudioEnabled)
                    } label: {
                        lightweightIconButton("xmark")
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            if let platform = session.activeShow?.platform {
                                Text(platform.shortBadge)
                                    .font(.system(size: 10, weight: .heavy))
                                    .foregroundStyle(.black)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(accentColor, in: Capsule())
                            }
                            Text(session.activeShow?.title ?? "映多")
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                        }
                        if let ep = session.currentEpisode {
                            let qualitySuffix = session.selectedStream.map { " · \($0.qualityName)" } ?? ""
                            Text("\(ep.indexLabel) \(ep.subTitle)\(qualitySuffix)")
                                .font(.caption2)
                                .foregroundStyle(.white.opacity(0.84))
                                .lineLimit(1)
                        }
                    }

                    Spacer(minLength: 8)

                    if session.activeEngine == .nativeAVPlayer {
                        AirPlayRoutePickerButton()
                            .frame(width: 40, height: 40)
                            .background(Color.black.opacity(0.48), in: Circle())
                            .overlay(Circle().strokeBorder(.white.opacity(0.22), lineWidth: 0.8))

                        Button {
                            session.togglePictureInPicture()
                        } label: {
                            lightweightIconButton("pip.enter")
                        }
                    }

                    Button {
                        withAnimation {
                            isGestureLocked = true
                            showControls = false
                        }
                        revealUnlockHintBriefly()
                    } label: {
                        lightweightIconButton("lock.open")
                    }

                    Button {
                        withAnimation { session.isCleanScreen.toggle() }
                    } label: {
                        lightweightIconButton("eye.slash")
                    }

                    Button {
                        withAnimation(.spring(duration: 0.25)) {
                            isFullScreenExpanded.toggle()
                        }
                    } label: {
                        lightweightIconButton(isFullScreenExpanded ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                    }
                }
                .padding(.leading, 14)
                .padding(.trailing, topTrailingPadding)
                .padding(.top, max(layout.topOcclusionInset + 8, 12))
                .padding(.bottom, 12)
                .background(
                    LinearGradient(colors: [.black.opacity(0.78), .clear], startPoint: .top, endPoint: .bottom)
                )

                Spacer()

                // Enlarged Bottom Transport Bar (44pt HIG buttons + spacious pills)
                if isVisible && !layout.posture.isHalfFolded && session.activeEngine == .nativeAVPlayer {
                    let shownTime = isDraggingSlider ? sliderPreviewTime : session.currentTime
                    let progressRatio = session.duration > 1 ? min(max(shownTime / session.duration, 0), 1) : 0

                    VStack(spacing: 6) {
                        if isDraggingSlider {
                            GeometryReader { barGeo in
                                let previewW: CGFloat = 168
                                let halfW = previewW / 2
                                let rawX = barGeo.size.width * progressRatio
                                let clampedX = min(max(halfW, rawX), max(halfW, barGeo.size.width - halfW))
                                ScrubThumbnailPreviewView(
                                    previewPlayer: session.scrubPreviewPlayer,
                                    isPreviewReady: session.isScrubPreviewReady,
                                    previewSeconds: sliderPreviewTime,
                                    duration: session.duration
                                )
                                .position(x: clampedX, y: 62)
                            }
                            .frame(height: 124)
                            .transition(.opacity)
                        }

                        TapSeekProgressBar(
                            currentTime: shownTime,
                            duration: session.duration,
                            trackHeight: isFullScreenExpanded ? 6.0 : 5.0,
                            onScrubbingChanged: { scrubbing, preview in
                                isDraggingSlider = scrubbing
                                sliderPreviewTime = preview
                                if scrubbing {
                                    autoHideTask?.cancel()
                                    session.seekScrubPreview(to: preview)
                                } else {
                                    scheduleControlsAutoHide()
                                }
                            },
                            onCommitSeek: { target in
                                session.seek(to: target)
                            }
                        )

                        HStack(spacing: 10) {
                            Button {
                                session.togglePlayPause()
                                scheduleControlsAutoHide()
                            } label: {
                                Image(systemName: session.isPlaying ? "pause.fill" : "play.fill")
                                    .font(.title2.weight(.semibold))
                                    .foregroundStyle(.white)
                                    .frame(width: 44, height: 44)
                                    .background(Color.white.opacity(0.12), in: Circle())
                                    .contentShape(Circle())
                            }
                            .buttonStyle(.plain)

                            Button {
                                session.playNextEpisode()
                                scheduleControlsAutoHide()
                            } label: {
                                Image(systemName: "forward.end.fill")
                                    .font(.title3.weight(.semibold))
                                    .foregroundStyle(.white)
                                    .frame(width: 44, height: 44)
                                    .background(Color.white.opacity(0.10), in: Circle())
                                    .contentShape(Circle())
                            }
                            .buttonStyle(.plain)

                            Text("\(PlayerGestureOverlay.formatTime(shownTime)) / \(PlayerGestureOverlay.formatTime(session.duration))")
                                .font(.caption.monospacedDigit().weight(.medium))
                                .foregroundStyle(.white.opacity(0.92))
                                .padding(.leading, 2)

                            Spacer(minLength: 4)

                            if let streams = session.resolvedPlayback?.streams, !streams.isEmpty {
                                Menu {
                                    ForEach(streams) { s in
                                        Button {
                                            session.switchQuality(s)
                                        } label: {
                                            let suffix = s.isVIPLocked ? " (需VIP)" : (session.selectedStream?.id == s.id ? " ✓" : "")
                                            Text("\(s.qualityName)\(suffix)")
                                        }
                                    }
                                } label: {
                                    Text(session.selectedStream?.qualityName ?? "清晰度")
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(accentColor)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 8)
                                        .background(Color.black.opacity(0.56), in: Capsule())
                                        .overlay(Capsule().strokeBorder(accentColor.opacity(0.55), lineWidth: 0.9))
                                }
                            }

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
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 8)
                                    .background(Color.black.opacity(0.56), in: Capsule())
                                    .overlay(Capsule().strokeBorder(.white.opacity(0.24), lineWidth: 0.8))
                            }

                            Button {
                                preferences.danmakuEnabled.toggle()
                                scheduleControlsAutoHide()
                            } label: {
                                Text(preferences.danmakuEnabled ? "弹开" : "弹关")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(preferences.danmakuEnabled ? accentColor : .white.opacity(0.8))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 8)
                                    .background(Color.black.opacity(0.56), in: Capsule())
                                    .overlay(Capsule().strokeBorder(.white.opacity(0.24), lineWidth: 0.8))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.leading, 14)
                    .padding(.trailing, topTrailingPadding)
                    .padding(.bottom, isFullScreenExpanded ? 18 : 12)
                    .padding(.top, 16)
                    .background(
                        LinearGradient(colors: [.clear, .black.opacity(0.84)], startPoint: .top, endPoint: .bottom)
                    )
                }
            }
        }
    }

    private func lightweightIconButton(_ systemName: String) -> some View {
        let size: CGFloat = isFullScreenExpanded ? 42 : 40
        return Image(systemName: systemName)
            .font(.system(size: isFullScreenExpanded ? 16 : 15, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(Color.black.opacity(0.48), in: Circle())
            .overlay(Circle().strokeBorder(.white.opacity(0.22), lineWidth: 0.85))
            .contentShape(Circle())
    }

    @ViewBuilder
    private var secondaryPaneView: some View {
        switch layout.posture {
        case .halfFoldTabletop:
            TabletopControlDeck(session: session, preferences: preferences)
        default:
            let trailingGap: CGFloat = layout.posture == .innerLandscapeSplit ? 62 : 0
            let epStyle: EpisodeGridStyle = {
                switch layout.posture {
                case .outerCompact: return .outerOneHanded
                case .innerLandscapeSplit: return .innerSidePanel
                default: return .standard
                }
            }()

            let isSingleMovie = session.isSingleMoviePresentation

            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    Picker("", selection: $selectedPanelTab) {
                        ForEach(SidePanelTab.allCases, id: \.self) { tab in
                            let label = (tab == .episodes && isSingleMovie) ? "影院详情" : tab.rawValue
                            Text(label).tag(tab)
                        }
                    }
                    .pickerStyle(.segmented)

                    Button {
                        Task { await session.refreshEpisodes() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.primary)
                            .padding(8)
                            .background(.ultraThinMaterial, in: Circle())
                    }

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
                .padding(.bottom, 10)
                .padding(.leading, 12)
                .padding(.trailing, 12 + trailingGap)

                Divider()

                switch selectedPanelTab {
                case .episodes:
                    if isSingleMovie, let show = session.activeShow {
                        cinemaMovieDetailPanel(show: show)
                            .padding(.trailing, trailingGap)
                    } else {
                        EpisodeGridPanel(session: session, layoutStyle: epStyle)
                            .padding(.trailing, trailingGap)
                    }
                case .comments:
                    CommentListPanel(session: session)
                        .padding(.trailing, trailingGap)
                case .info:
                    streamAndInfoPanel
                        .padding(.trailing, trailingGap)
                }
            }
            .background(Color(uiColor: .systemBackground))
        }
    }

    /// MarcoMovie v0.8.10 inspired Single-Movie Cinema Detail card replacing redundant 1-tile episode grids.
    private func cinemaMovieDetailPanel(show: MGTVShow) -> some View {
        let related = dataService.relatedShows(for: show, limit: 6)
        return ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .top, spacing: 14) {
                    CachedMGTVImage(urlString: show.coverURL) {
                        Color.orange.opacity(0.18)
                    }
                    .frame(width: 96, height: 132)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(.white.opacity(0.14), lineWidth: 0.8)
                    )

                    VStack(alignment: .leading, spacing: 6) {
                        Text(show.title)
                            .font(.headline.weight(.bold))
                            .lineLimit(2)

                        HStack(spacing: 6) {
                            if !show.year.isEmpty {
                                Text(show.year)
                                    .font(.caption2.weight(.semibold))
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 3)
                                    .background(.secondary.opacity(0.16), in: Capsule())
                            }
                            if !show.badgeText.isEmpty {
                                Text(show.badgeText)
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(.black)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 3)
                                    .background(Color.orange, in: Capsule())
                            }
                            if !show.score.isEmpty && show.score != "0" && show.score != "0.0" {
                                Label(show.score, systemImage: "star.fill")
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(.orange)
                            }
                        }

                        if !show.kinds.isEmpty {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 5) {
                                    ForEach(show.kinds.prefix(4), id: \.self) { tag in
                                        Text(tag)
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                            .padding(.horizontal, 7)
                                            .padding(.vertical, 2.5)
                                            .background(.secondary.opacity(0.12), in: Capsule())
                                    }
                                }
                            }
                        }

                        if !show.subtitle.isEmpty {
                            Text(show.subtitle)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        }
                    }
                }

                if !show.story.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("剧情简介")
                            .font(.subheadline.weight(.bold))
                        Text(show.story)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineSpacing(3)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }

                if let streams = session.resolvedPlayback?.streams, !streams.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("快速切换画质")
                            .font(.subheadline.weight(.bold))
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(streams) { stream in
                                    let isSelected = session.selectedStream?.id == stream.id
                                    Button {
                                        session.switchQuality(stream)
                                    } label: {
                                        Text(stream.isVIPLocked ? "\(stream.qualityName) · VIP" : stream.qualityName)
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(isSelected ? Color.black : (stream.isVIPLocked ? Color.secondary : Color.primary))
                                            .padding(.horizontal, 12)
                                            .padding(.vertical, 7)
                                            .background(
                                                isSelected ? Color.orange : Color.secondary.opacity(0.14),
                                                in: Capsule()
                                            )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                }

                if !related.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("相关推荐")
                            .font(.subheadline.weight(.bold))
                        let cols = [
                            GridItem(.flexible(), spacing: 10),
                            GridItem(.flexible(), spacing: 10)
                        ]
                        LazyVGrid(columns: cols, spacing: 12) {
                            ForEach(related) { item in
                                Button {
                                    session.openShow(item)
                                } label: {
                                    PosterCardView(show: item)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
            .padding(14)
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
                    HStack {
                        Text("清晰度选择")
                            .font(.headline)
                        Spacer()
                        Text("首选：\(preferences.preferredQualityName)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    if let streams = session.resolvedPlayback?.streams, !streams.isEmpty {
                        ForEach(streams) { stream in
                            let selected = session.selectedStream?.id == stream.id
                            Button {
                                session.switchQuality(stream)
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
                        Text("当前通过 WebKit 移动兼容引擎播放，可在视频画面内直接切换清晰度。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("自动跳过片头片尾（连播追剧）")
                        .font(.headline)

                    HStack {
                        Text("跳过片头")
                            .font(.subheadline)
                        Spacer()
                        Picker("", selection: $preferences.skipIntroSeconds) {
                            Text("关闭").tag(0.0)
                            Text("30秒").tag(30.0)
                            Text("60秒").tag(60.0)
                            Text("90秒").tag(90.0)
                            Text("120秒").tag(120.0)
                            Text("150秒").tag(150.0)
                        }
                        .pickerStyle(.menu)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 10))

                    HStack {
                        Text("跳过片尾")
                            .font(.subheadline)
                        Spacer()
                        Picker("", selection: $preferences.skipOutroSeconds) {
                            Text("关闭").tag(0.0)
                            Text("30秒").tag(30.0)
                            Text("60秒").tag(60.0)
                            Text("90秒").tag(90.0)
                            Text("120秒").tag(120.0)
                        }
                        .pickerStyle(.menu)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 10))
                    HStack {
                        Text("睡眠定时关闭")
                            .font(.subheadline)
                        Spacer()
                        Menu {
                            ForEach(SleepTimerOption.allOptions, id: \.self) { opt in
                                Button {
                                    session.setSleepTimer(opt)
                                } label: {
                                    Text(session.sleepTimerOption == opt ? "\(opt.title) ✓" : opt.title)
                                }
                            }
                        } label: {
                            let labelText: String = {
                                if let sec = session.sleepTimerRemainingSeconds {
                                    return "剩余 \(sec / 60):\(String(format: "%02d", sec % 60))"
                                }
                                return session.sleepTimerOption.title
                            }()
                            Text(labelText)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(session.sleepTimerOption == .off ? Color.secondary : Color.orange)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 10))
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
