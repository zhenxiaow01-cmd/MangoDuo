import AVFoundation
import AVKit
import Combine
import CoreImage
import MediaPlayer
import SwiftUI
import UIKit
import WebKit

public enum SleepTimerOption: Equatable, Hashable, Sendable {
    case off
    case endOfEpisode
    case minutes(Int)

    public var title: String {
        switch self {
        case .off: return "关闭"
        case .endOfEpisode: return "播完本集"
        case .minutes(let m): return "\(m) 分钟后"
        }
    }

    public static let allOptions: [SleepTimerOption] = [
        .off, .endOfEpisode, .minutes(15), .minutes(30), .minutes(60)
    ]
}

/// Pure, unit-testable stream ordering resolver inspired by MarcoMovie's `PlaybackLineSelectionResolver`.
/// Locks the user's explicitly selected quality so folding, rotation, or auto-next never silently reverts.
public enum StreamSelectionResolver {
    public static func orderNativeStreams(
        from streams: [MGTVStreamOption],
        lockedQualityName: String?,
        preferredQualityName: String
    ) -> [MGTVStreamOption] {
        let unlocked = streams.filter { !$0.isDRM && !$0.isVIPLocked && !$0.url.isEmpty }
        guard !unlocked.isEmpty else { return [] }

        let target = (lockedQualityName?.isEmpty == false ? lockedQualityName : nil)
            ?? (preferredQualityName != "自动最高" ? preferredQualityName : nil)

        if let target,
           let idx = unlocked.firstIndex(where: { $0.qualityName == target || $0.qualityName.contains(target) }) {
            var reordered = [unlocked[idx]]
            for (i, item) in unlocked.enumerated() where i != idx {
                reordered.append(item)
            }
            return reordered
        }
        return unlocked
    }
}

/// Root-owned playback session store ensuring folding, unfolding, and rotation
/// on iPhone Duo NEVER tear down or interrupt active playback.
@MainActor
public final class PlaybackSessionStore: ObservableObject {
    @Published public var activeShow: MGTVShow? = nil
    @Published public var episodes: [MGTVEpisode] = []
    @Published public var hasMoreEpisodes: Bool = false
    @Published public var isLoadingMoreEpisodes: Bool = false
    @Published public var currentEpisode: MGTVEpisode? = nil
    @Published public var comments: [MGTVComment] = []
    @Published public var hasMoreComments: Bool = false
    @Published public var isLoadingMoreComments: Bool = false
    @Published public var danmakuItems: [MGTVDanmakuItem] = []

    @Published public var resolvedPlayback: MGTVResolvedPlayback? = nil
    @Published public var selectedStream: MGTVStreamOption? = nil
    @Published public var activeEngine: ActivePlaybackEngine = .nativeAVPlayer
    @Published public var isPresentingPlayer: Bool = false
    @Published public var isMinimizedMiniPlayer: Bool = false

    @Published public var isPlaying: Bool = false
    @Published public var isMuted: Bool = false
    @Published public var isBuffering: Bool = false
    @Published public var currentTime: Double = 0
    @Published public var duration: Double = 0
    @Published public var playbackRate: Double = 1.0
    @Published public var isTempSpeedBoost: Bool = false
    @Published public var isCleanScreen: Bool = false
    @Published public var ambientColor: Color = Color(red: 0.12, green: 0.08, blue: 0.05)
    @Published public var statusToast: String? = nil
    @Published public var nextEpisodeCountdown: Int? = nil
    @Published public var showSkipIntroPill: Bool = false
    @Published public var sleepTimerOption: SleepTimerOption = .off
    @Published public var sleepTimerRemainingSeconds: Int? = nil
    @Published public var isScrubPreviewReady: Bool = false

    public let avPlayer = AVPlayer()
    /// Dedicated muted, lowest-bitrate secondary AVPlayer powering Netflix-style real-time
    /// scrub thumbnail previews over HLS without stalling or interrupting the main player.
    public let scrubPreviewPlayer: AVPlayer = {
        let p = AVPlayer()
        p.isMuted = true
        p.automaticallyWaitsToMinimizeStalling = false
        return p
    }()
    public let webPlayerController = CleanWebKitPlayerController()
    public var preferences: PlayerUserPreferences

    private var timeObserverToken: Any?
    private var itemStatusCancellable: AnyCancellable?
    private var timeControlStatusCancellable: AnyCancellable?
    private var audioInterruptCancellable: AnyCancellable?
    private var routeChangeCancellable: AnyCancellable?
    private var didPlayToEndCancellable: AnyCancellable?
    private var activeLoadTask: Task<Void, Never>?
    private var playbackToken = UUID()
    private var streamSelectionGeneration: Int = 0
    private var lockedQualityName: String? = nil
    private var episodesPage: Int = 1
    private var commentsPage: Int = 1
    private var fallbackWatchdogTask: Task<Void, Never>?
    private var fallbackStreamQueue: [MGTVStreamOption] = []
    private var nextEpisodeCountdownTask: Task<Void, Never>?
    private var sleepTimerTask: Task<Void, Never>?
    private var lastScrubPreviewSeekAt: CFTimeInterval = 0
    private var dismissedNextCardForVideoId: String = ""
    private var skippedIntroForVideoId: String = ""
    private var ambientTimerTask: Task<Void, Never>?
    private var videoOutput: AVPlayerItemVideoOutput?
    private let ciContext = CIContext(options: [.useSoftwareRenderer: false])
    private var lastSavedHistoryTick: Double = 0
    private var preBoostRate: Double = 1.0
    private weak var pipController: AVPictureInPictureController?

    public init(preferences: PlayerUserPreferences) {
        self.preferences = preferences
        self.playbackRate = preferences.defaultPlaybackRate
        configureAudioSession()
        configureRemoteCommands()
        installTimeObserver()
        installHardwareStateObservers()
    }

    deinit {
        if let token = timeObserverToken {
            avPlayer.removeTimeObserver(token)
        }
    }

    public func registerPiPController(_ controller: AVPictureInPictureController?) {
        self.pipController = controller
    }

    public func togglePictureInPicture() {
        guard let pip = pipController else {
            showToast("当前播放引擎暂不支持系统画中画")
            return
        }
        if pip.isPictureInPictureActive {
            pip.stopPictureInPicture()
        } else if pip.isPictureInPicturePossible {
            pip.startPictureInPicture()
        }
    }

    public func openShow(_ show: MGTVShow, resumeSeconds: Double = 0) {
        activeLoadTask?.cancel()
        let token = UUID()
        playbackToken = token

        activeShow = show
        episodes = []
        episodesPage = 1
        hasMoreEpisodes = false
        isMinimizedMiniPlayer = false
        isPresentingPlayer = true
        isBuffering = true
        comments = []
        danmakuItems = []
        currentTime = resumeSeconds

        activeLoadTask = Task {
            let pageResult = await MGTVDataService.shared.fetchEpisodesPage(
                clipId: show.clipId,
                videoId: show.videoId,
                page: 1,
                platform: show.platform
            )
            guard !Task.isCancelled, self.playbackToken == token else { return }

            if !pageResult.episodes.isEmpty {
                self.episodes = pageResult.episodes
                self.hasMoreEpisodes = pageResult.hasMore

                // Smart Netflix-style auto-resume: if opened from Home/Search with resumeSeconds == 0,
                // automatically jump back to the last watched episode and timestamp for this show!
                var target = pageResult.episodes.first(where: { !$0.videoId.isEmpty && $0.videoId == show.videoId }) ?? pageResult.episodes[0]
                var startSec = resumeSeconds
                if resumeSeconds == 0,
                   let lastRecord = MGTVDataService.shared.lastWatchedRecord(forClipId: show.clipId),
                   lastRecord.platform == show.platform,
                   let savedEp = pageResult.episodes.first(where: { $0.videoId == lastRecord.videoId }) {
                    let savedPos = MGTVDataService.shared.resumePosition(forVideoId: savedEp.videoId)
                    if savedPos > 10 {
                        target = savedEp
                        startSec = savedPos
                        self.showToast("已为你续播 \(savedEp.indexLabel) \(PlayerGestureOverlay.formatTime(savedPos))")
                    }
                }
                await self.playEpisode(target, startAt: startSec)
            } else {
                let fallbackEp = MGTVEpisode(
                    videoId: show.videoId.isEmpty ? show.clipId : show.videoId,
                    clipId: show.clipId,
                    indexLabel: "正片",
                    title: show.title,
                    subTitle: show.subtitle,
                    durationText: "",
                    coverURL: show.coverURL,
                    isVIP: false,
                    isTrailer: false,
                    platform: show.platform
                )
                self.episodes = [fallbackEp]
                self.hasMoreEpisodes = false
                await self.playEpisode(fallbackEp, startAt: resumeSeconds)
            }
        }
    }

    public func refreshEpisodes() async {
        guard let show = activeShow else { return }
        let pageResult = await MGTVDataService.shared.fetchEpisodesPage(
            clipId: show.clipId,
            videoId: currentEpisode?.videoId ?? show.videoId,
            page: 1,
            platform: show.platform
        )
        if !pageResult.episodes.isEmpty {
            episodes = pageResult.episodes
            episodesPage = 1
            hasMoreEpisodes = pageResult.hasMore
            showToast("已刷新最新分集（共 \(episodes.count) 期/集）")
        }
    }

    public func loadMoreEpisodes() async {
        guard !isLoadingMoreEpisodes, hasMoreEpisodes, let show = activeShow else { return }
        isLoadingMoreEpisodes = true
        defer { isLoadingMoreEpisodes = false }

        let nextPage = episodesPage + 1
        let pageResult = await MGTVDataService.shared.fetchEpisodesPage(
            clipId: show.clipId,
            videoId: currentEpisode?.videoId ?? show.videoId,
            page: nextPage,
            platform: show.platform
        )
        let existing = Set(episodes.map(\.videoId))
        let uniqueNew = pageResult.episodes.filter { !existing.contains($0.videoId) }
        if !uniqueNew.isEmpty {
            episodes.append(contentsOf: uniqueNew)
            episodesPage = nextPage
            hasMoreEpisodes = pageResult.hasMore
        } else {
            hasMoreEpisodes = false
        }
    }

    public func playEpisode(_ episode: MGTVEpisode, startAt seconds: Double = 0) async {
        fallbackWatchdogTask?.cancel()
        nextEpisodeCountdownTask?.cancel()
        nextEpisodeCountdown = nil
        showSkipIntroPill = false
        let token = UUID()
        playbackToken = token

        // Auto-skip intro if enabled and starting a fresh non-trailer episode.
        var effectiveStart = seconds
        if seconds == 0 && !episode.isTrailer && preferences.skipIntroSeconds > 0 {
            effectiveStart = preferences.skipIntroSeconds
            skippedIntroForVideoId = episode.videoId
            showToast("已自动跳过片头 \(Int(preferences.skipIntroSeconds)) 秒")
        }

        currentEpisode = episode
        isBuffering = true
        currentTime = effectiveStart
        duration = 0
        danmakuItems = []
        comments = []
        commentsPage = 1
        hasMoreComments = false
        isScrubPreviewReady = false
        scrubPreviewPlayer.replaceCurrentItem(with: nil)

        let resolved = await MGTVDataService.shared.resolvePlayback(
            clipId: episode.clipId,
            videoId: episode.videoId,
            title: episode.displayTitle,
            platform: episode.platform
        )
        guard !Task.isCancelled, self.playbackToken == token else { return }
        self.resolvedPlayback = resolved

        // Load comments and initial danmaku slices (for Mango TV) concurrently.
        if episode.platform == .mgtv {
            Task {
                let loadedComments = await MGTVDataService.shared.fetchComments(videoId: episode.videoId, page: 1, platform: episode.platform)
                guard self.playbackToken == token else { return }
                self.comments = loadedComments
                self.commentsPage = 1
                self.hasMoreComments = loadedComments.count >= 10
            }
            Task {
                let initialSlice = max(0, Int(effectiveStart / 60))
                let items = await MGTVDanmakuService.shared.loadSliceIfNeeded(
                    videoId: episode.videoId,
                    clipId: episode.clipId,
                    minuteIndex: initialSlice
                )
                guard self.playbackToken == token else { return }
                self.danmakuItems = items
                if Int(effectiveStart) % 60 >= 35 {
                    let nextItems = await MGTVDanmakuService.shared.loadSliceIfNeeded(
                        videoId: episode.videoId,
                        clipId: episode.clipId,
                        minuteIndex: initialSlice + 1
                    )
                    guard self.playbackToken == token else { return }
                    self.danmakuItems = nextItems
                }
            }
        } else {
            // Save initial watch record for Tencent Video right away since WebKit handles playback natively.
            if let show = activeShow {
                let record = MGTVWatchRecord(
                    clipId: show.clipId,
                    videoId: episode.videoId,
                    title: show.title,
                    episodeTitle: episode.indexLabel,
                    coverURL: episode.coverURL.isEmpty ? show.coverURL : episode.coverURL,
                    positionSeconds: effectiveStart,
                    durationSeconds: 0,
                    updatedAt: Date(),
                    platform: .tencent
                )
                MGTVDataService.shared.saveWatchProgress(record)
            }
        }

        // Prepare lightweight low-bitrate scrub thumbnail preview player on the lowest unlocked HLS stream.
        configureScrubPreviewPlayer(from: resolved)

        switch preferences.enginePreference {
        case .webKitCompatible:
            fallbackStreamQueue = []
            activateWebKitFallback(urlString: resolved.webPageURL, startAt: effectiveStart)
        case .nativePreferred, .auto:
            let ordered = orderedNativeStreams(from: resolved)
            if let first = ordered.first {
                fallbackStreamQueue = Array(ordered.dropFirst())
                startNativeAVPlayer(
                    stream: first,
                    headers: resolved.headers,
                    startAt: effectiveStart,
                    allowFallback: preferences.enginePreference == .auto,
                    webURL: resolved.webPageURL
                )
            } else {
                fallbackStreamQueue = []
                activateWebKitFallback(urlString: resolved.webPageURL, startAt: effectiveStart)
            }
        }

        syncIdleTimer()
        updateNowPlayingMetadata()
    }

    public func loadMoreComments() async {
        guard !isLoadingMoreComments, hasMoreComments, let ep = currentEpisode else { return }
        isLoadingMoreComments = true
        defer { isLoadingMoreComments = false }

        let nextPage = commentsPage + 1
        let more = await MGTVDataService.shared.fetchComments(videoId: ep.videoId, page: nextPage)
        let existing = Set(comments.map(\.id))
        let unique = more.filter { !existing.contains($0.id) }
        if !unique.isEmpty {
            comments.append(contentsOf: unique)
            commentsPage = nextPage
            hasMoreComments = more.count >= 10
        } else {
            hasMoreComments = false
        }
    }

    /// Throttled keyframe-fast seek for the live scrub thumbnail preview window (~8 updates/sec).
    public func seekScrubPreview(to seconds: Double) {
        guard isScrubPreviewReady else { return }
        let now = CACurrentMediaTime()
        guard now - lastScrubPreviewSeekAt >= 0.11 else { return }
        lastScrubPreviewSeekAt = now

        let clamped = max(0, duration > 0 ? min(seconds, duration) : seconds)
        let target = CMTime(seconds: clamped, preferredTimescale: 600)
        let tol = CMTime(seconds: 2.0, preferredTimescale: 600)
        scrubPreviewPlayer.seek(to: target, toleranceBefore: tol, toleranceAfter: tol)
    }

    private func configureScrubPreviewPlayer(from resolved: MGTVResolvedPlayback) {
        // Pick the LOWEST-bitrate unlocked native HLS stream (typically 标清) for fast thumbnail decoding.
        let unlocked = resolved.streams.filter { !$0.isDRM && !$0.isVIPLocked && !$0.url.isEmpty }
        guard let lowest = unlocked.last, let url = URL(string: lowest.url) else {
            isScrubPreviewReady = false
            scrubPreviewPlayer.replaceCurrentItem(with: nil)
            return
        }
        let asset = AVURLAsset(url: url, options: [
            "AVURLAssetHTTPHeaderFieldsKey": resolved.headers,
            AVURLAssetAllowsCellularAccessKey: true
        ])
        let item = AVPlayerItem(asset: asset)
        item.preferredPeakBitRate = 350_000
        item.preferredForwardBufferDuration = 1.0
        scrubPreviewPlayer.replaceCurrentItem(with: item)
        scrubPreviewPlayer.pause()
        isScrubPreviewReady = true
    }

    public func toggleMute() {
        isMuted.toggle()
        avPlayer.isMuted = isMuted
        showToast(isMuted ? "已静音" : "已取消静音")
    }

    public func setSleepTimer(_ option: SleepTimerOption) {
        sleepTimerTask?.cancel()
        sleepTimerOption = option
        sleepTimerRemainingSeconds = nil

        switch option {
        case .off:
            showToast("已关闭睡眠定时")
        case .endOfEpisode:
            showToast("将在本集播完后自动暂停")
        case .minutes(let mins):
            let totalSec = mins * 60
            sleepTimerRemainingSeconds = totalSec
            showToast("将在 \(mins) 分钟后自动暂停")
            sleepTimerTask = Task { @MainActor [weak self] in
                var remaining = totalSec
                while remaining > 0, !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 1_000_000_000)
                    remaining -= 1
                    self?.sleepTimerRemainingSeconds = remaining
                }
                guard let self, !Task.isCancelled else { return }
                self.pause()
                self.sleepTimerOption = .off
                self.sleepTimerRemainingSeconds = nil
                self.showToast("睡眠定时已到，已为你暂停播放")
            }
        }
    }

    /// True when the active title is a single-entry movie or standalone special
    /// so DuoPlayerSceneView switches its side panel to a Cinema Detail layout instead of a 1-item grid.
    public var isSingleMoviePresentation: Bool {
        guard activeShow != nil else { return false }
        return episodes.count == 1 && !hasMoreEpisodes
    }

    public func switchQuality(_ stream: MGTVStreamOption) {
        guard let resolved = resolvedPlayback else { return }
        if stream.isVIPLocked {
            showToast("该清晰度需先在「设置」登录芒果 VIP 账号")
            return
        }
        let resume = currentTime
        streamSelectionGeneration += 1
        lockedQualityName = stream.qualityName
        selectedStream = stream
        preferences.preferredQualityName = stream.qualityName
        let unlocked = resolved.streams.filter { !$0.isDRM && !$0.isVIPLocked && !$0.url.isEmpty && $0.id != stream.id }
        fallbackStreamQueue = unlocked
        if stream.isDRM {
            activateWebKitFallback(urlString: resolved.webPageURL, startAt: resume)
        } else {
            startNativeAVPlayer(stream: stream, headers: resolved.headers, startAt: resume, allowFallback: true, webURL: resolved.webPageURL)
        }
        showToast("已锁定并记住清晰度：\(stream.qualityName)")
    }

    private func orderedNativeStreams(from resolved: MGTVResolvedPlayback) -> [MGTVStreamOption] {
        StreamSelectionResolver.orderNativeStreams(
            from: resolved.streams,
            lockedQualityName: lockedQualityName,
            preferredQualityName: preferences.preferredQualityName
        )
    }

    public func toggleEngineManually() {
        guard let resolved = resolvedPlayback else { return }
        let resume = currentTime
        if activeEngine == .nativeAVPlayer {
            activateWebKitFallback(urlString: resolved.webPageURL, startAt: resume)
            showToast("已切换至 WebKit 兼容引擎")
        } else if let stream = resolved.preferredNativeStream {
            startNativeAVPlayer(stream: stream, headers: resolved.headers, startAt: resume, allowFallback: false, webURL: resolved.webPageURL)
            showToast("已切换至原生 AVPlayer 引擎")
        } else {
            showToast("当前剧集受加密保护，需保持 WebKit 兼容引擎")
        }
    }

    public func togglePlayPause() {
        if isPlaying {
            pause()
        } else {
            play()
        }
    }

    public func play() {
        isPlaying = true
        switch activeEngine {
        case .nativeAVPlayer:
            avPlayer.playImmediately(atRate: Float(effectiveRate))
        case .webKitFallback:
            webPlayerController.play()
            webPlayerController.setRate(effectiveRate)
        }
        syncIdleTimer()
        updateNowPlayingMetadata()
    }

    public func pause() {
        isPlaying = false
        switch activeEngine {
        case .nativeAVPlayer:
            avPlayer.pause()
        case .webKitFallback:
            webPlayerController.pause()
        }
        syncIdleTimer()
        updateNowPlayingMetadata()
    }

    public func seek(to seconds: Double) {
        let clamped = max(0, duration > 0 ? min(seconds, duration) : seconds)
        currentTime = clamped
        switch activeEngine {
        case .nativeAVPlayer:
            let target = CMTime(seconds: clamped, preferredTimescale: 600)
            avPlayer.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero)
        case .webKitFallback:
            webPlayerController.seek(to: clamped)
        }
        prefetchDanmakuIfNeeded(at: clamped)
        updateNowPlayingMetadata()
    }

    public func skip(by delta: Double) {
        seek(to: currentTime + delta)
    }

    public func setPlaybackRate(_ rate: Double) {
        playbackRate = rate
        preferences.defaultPlaybackRate = rate
        applyActiveRate()
        showToast("倍速 \(String(format: "%.2g", rate))x")
    }

    public func setTempSpeedBoost(_ active: Bool) {
        if active && !isTempSpeedBoost {
            preBoostRate = playbackRate
            isTempSpeedBoost = true
            applyActiveRate()
        } else if !active && isTempSpeedBoost {
            isTempSpeedBoost = false
            playbackRate = preBoostRate
            applyActiveRate()
        }
    }

    public var nextPlayableEpisode: MGTVEpisode? {
        guard let current = currentEpisode,
              let idx = episodes.firstIndex(of: current),
              idx + 1 < episodes.count else { return nil }
        return episodes[idx + 1]
    }

    /// Netflix-style one-tap Skip Intro action.
    public func skipIntroNow() {
        let jumpTarget = preferences.skipIntroSeconds > 0 ? max(currentTime + 15, preferences.skipIntroSeconds) : (currentTime + 90)
        if let vid = currentEpisode?.videoId {
            skippedIntroForVideoId = vid
        }
        showSkipIntroPill = false
        seek(to: jumpTarget)
        showToast("已跳过片头")
    }

    public func cancelNextEpisodeCountdown() {
        nextEpisodeCountdownTask?.cancel()
        nextEpisodeCountdown = nil
        if let vid = currentEpisode?.videoId {
            dismissedNextCardForVideoId = vid
        }
    }

    public func playNextEpisode() {
        nextEpisodeCountdownTask?.cancel()
        nextEpisodeCountdown = nil
        guard let next = nextPlayableEpisode else {
            showToast("已是最后一集")
            return
        }
        Task { await playEpisode(next, startAt: 0) }
    }

    public func sendLocalDanmaku(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let ep = currentEpisode else { return }
        danmakuItems = MGTVDanmakuService.shared.appendLocalDanmaku(
            videoId: ep.videoId,
            content: trimmed,
            at: currentTime
        )
        showToast("弹幕已发送")
    }

    public func minimizeToMiniPlayer() {
        isPresentingPlayer = false
        isMinimizedMiniPlayer = true
        isCleanScreen = false
        syncIdleTimer()
    }

    public func expandFromMiniPlayer() {
        isMinimizedMiniPlayer = false
        isPresentingPlayer = true
        syncIdleTimer()
    }

    public func handleScenePhaseChange(_ phase: ScenePhase) {
        switch phase {
        case .background:
            ScreenAwakeGuard.shared.releaseAll()
            guard activeEngine == .nativeAVPlayer else { return }
            let pipActive = pipController?.isPictureInPictureActive ?? false
            if !preferences.backgroundAudioEnabled && !pipActive && isPlaying {
                avPlayer.pause()
                isPlaying = false
            }
        case .active:
            syncIdleTimer()
            if activeEngine == .nativeAVPlayer && isPlaying && avPlayer.rate == 0 {
                avPlayer.playImmediately(atRate: Float(effectiveRate))
            }
        default:
            break
        }
    }

    public func dismissPlayer(keepAudioInBackground: Bool = false) {
        if !keepAudioInBackground {
            pause()
        }
        isPresentingPlayer = false
        isMinimizedMiniPlayer = false
        isCleanScreen = false
        scrubPreviewPlayer.replaceCurrentItem(with: nil)
        isScrubPreviewReady = false
        syncIdleTimer()
    }

    /// Reference-counted screen awake synchronization preventing state races across
    /// full-screen playback, half-folded tabletop mode, mini-player, and pause/background.
    private func syncIdleTimer() {
        ScreenAwakeGuard.shared.setActive(isPlaying && isPresentingPlayer, reason: "player.active")
    }

    public func showToast(_ text: String) {
        statusToast = text
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            if self?.statusToast == text {
                self?.statusToast = nil
            }
        }
    }

    private var effectiveRate: Double {
        isTempSpeedBoost ? max(2.0, playbackRate) : playbackRate
    }

    private func applyActiveRate() {
        guard isPlaying else { return }
        switch activeEngine {
        case .nativeAVPlayer:
            avPlayer.rate = Float(effectiveRate)
        case .webKitFallback:
            webPlayerController.setRate(effectiveRate)
        }
    }

    private func startNativeAVPlayer(
        stream: MGTVStreamOption,
        headers: [String: String],
        startAt seconds: Double,
        allowFallback: Bool,
        webURL: String
    ) {
        guard let url = URL(string: stream.url) else {
            activateWebKitFallback(urlString: webURL, startAt: seconds)
            return
        }

        webPlayerController.pause()
        activeEngine = .nativeAVPlayer
        selectedStream = stream
        streamSelectionGeneration += 1
        let activeGeneration = streamSelectionGeneration

        let asset = AVURLAsset(url: url, options: [
            "AVURLAssetHTTPHeaderFieldsKey": headers,
            AVURLAssetAllowsCellularAccessKey: true
        ])
        let item = AVPlayerItem(asset: asset)
        let output = AVPlayerItemVideoOutput(pixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
        ])
        item.add(output)
        self.videoOutput = output

        avPlayer.replaceCurrentItem(with: item)
        didPlayToEndCancellable = NotificationCenter.default
            .publisher(for: .AVPlayerItemDidPlayToEndTime, object: item)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self else { return }
                if self.sleepTimerOption == .endOfEpisode {
                    self.pause()
                    self.sleepTimerOption = .off
                    self.showToast("本集已播完，睡眠定时已自动暂停")
                    return
                }
                if self.preferences.autoPlayNextEpisode {
                    self.playNextEpisode()
                }
            }

        if seconds > 1 {
            avPlayer.seek(to: CMTime(seconds: seconds, preferredTimescale: 600))
        }
        avPlayer.playImmediately(atRate: Float(effectiveRate))
        isPlaying = true
        syncIdleTimer()

        itemStatusCancellable = item.publisher(for: \.status)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] status in
                guard let self, self.streamSelectionGeneration == activeGeneration else { return }
                switch status {
                case .readyToPlay:
                    self.isBuffering = false
                    self.fallbackWatchdogTask?.cancel()
                    let dur = item.duration.seconds
                    if dur.isFinite && dur > 0 { self.duration = dur }
                    self.startAmbientSampler()
                case .failed:
                    if allowFallback {
                        self.tryNextNativeStreamOrWebKit(headers: headers, webURL: webURL, reason: "流加载失败")
                    }
                default:
                    break
                }
            }

        if allowFallback {
            fallbackWatchdogTask?.cancel()
            fallbackWatchdogTask = Task { @MainActor [weak self] in
                // Allow 8.5s for high-bitrate VIP 1080P HLS streams before cascading down.
                try? await Task.sleep(nanoseconds: 8_500_000_000)
                guard let self, !Task.isCancelled, self.streamSelectionGeneration == activeGeneration else { return }
                if self.activeEngine == .nativeAVPlayer,
                   self.avPlayer.currentItem?.status != .readyToPlay {
                    self.tryNextNativeStreamOrWebKit(headers: headers, webURL: webURL, reason: "起播超时")
                }
            }
        }
    }

    /// Cascades through lower unlocked native HLS tiers (e.g. 蓝光 -> 超清 -> 高清 -> 标清)
    /// inside AVPlayer before ever touching WebKit fallback!
    private func tryNextNativeStreamOrWebKit(headers: [String: String], webURL: String, reason: String) {
        if !fallbackStreamQueue.isEmpty {
            let nextStream = fallbackStreamQueue.removeFirst()
            showToast("\(selectedStream?.qualityName ?? "当前画质")\(reason)，自动切至\(nextStream.qualityName)")
            startNativeAVPlayer(
                stream: nextStream,
                headers: headers,
                startAt: currentTime,
                allowFallback: true,
                webURL: webURL
            )
        } else {
            activateWebKitFallback(urlString: webURL, startAt: currentTime)
            showToast("\(reason)，已切至兼容模式")
        }
    }

    private func activateWebKitFallback(urlString: String, startAt seconds: Double) {
        fallbackWatchdogTask?.cancel()
        ambientTimerTask?.cancel()
        avPlayer.pause()
        avPlayer.replaceCurrentItem(with: nil)

        activeEngine = .webKitFallback
        isBuffering = false
        isPlaying = true
        webPlayerController.load(urlString: urlString, aspect: preferences.aspectPreference)
        if seconds > 1 {
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                self?.webPlayerController.seek(to: seconds)
            }
        }
    }

    private func installTimeObserver() {
        let interval = CMTime(seconds: 0.5, preferredTimescale: 600)
        timeObserverToken = avPlayer.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            Task { @MainActor [weak self] in
                guard let self, self.activeEngine == .nativeAVPlayer else { return }
                let sec = time.seconds
                if sec.isFinite && sec >= 0 {
                    self.currentTime = sec
                    self.prefetchDanmakuIfNeeded(at: sec)
                    self.persistProgressIfNeeded(at: sec)
                    self.evaluateNetflixOverlays(at: sec)
                }
                if let dur = self.avPlayer.currentItem?.duration.seconds, dur.isFinite && dur > 0 {
                    self.duration = dur
                }
            }
        }
    }

    /// Drives Netflix-style Skip Intro pill (during 0:04..2:15) and Next-Episode countdown card near outro.
    private func evaluateNetflixOverlays(at seconds: Double) {
        guard let ep = currentEpisode else { return }

        // 1. Show Netflix "跳过片头" pill on non-trailer full episodes between 4s and 135s.
        let shouldShowIntro = !ep.isTrailer
            && duration > 300
            && seconds >= 4
            && seconds <= 135
            && skippedIntroForVideoId != ep.videoId
        if showSkipIntroPill != shouldShowIntro {
            withAnimation(.easeInOut(duration: 0.2)) {
                showSkipIntroPill = shouldShowIntro
            }
        }

        // 2. Show Netflix "即将播放下一集" 5s countdown near outro (unless sleep timer is set to endOfEpisode).
        guard preferences.autoPlayNextEpisode,
              sleepTimerOption != .endOfEpisode,
              nextPlayableEpisode != nil,
              dismissedNextCardForVideoId != ep.videoId,
              nextEpisodeCountdown == nil,
              duration > 180 else { return }

        let triggerWindow = max(12.0, preferences.skipOutroSeconds)
        let remaining = duration - seconds
        if remaining > 0.5 && remaining <= triggerWindow {
            startNextEpisodeCountdown(for: ep.videoId)
        }
    }

    private func startNextEpisodeCountdown(for videoId: String) {
        nextEpisodeCountdownTask?.cancel()
        nextEpisodeCountdown = 5
        nextEpisodeCountdownTask = Task { @MainActor [weak self] in
            for tick in stride(from: 4, through: 0, by: -1) {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard let self, !Task.isCancelled, self.currentEpisode?.videoId == videoId else { return }
                if tick == 0 {
                    self.playNextEpisode()
                } else {
                    self.nextEpisodeCountdown = tick
                }
            }
        }
    }

    private func prefetchDanmakuIfNeeded(at seconds: Double) {
        guard let ep = currentEpisode else { return }
        let minuteIdx = max(0, Int(seconds / 60))
        let shouldPreloadNext = (Int(seconds) % 60) >= 40
        let token = playbackToken
        Task {
            let items = await MGTVDanmakuService.shared.loadSliceIfNeeded(
                videoId: ep.videoId,
                clipId: ep.clipId,
                minuteIndex: minuteIdx
            )
            guard self.playbackToken == token else { return }
            if items.count != self.danmakuItems.count {
                self.danmakuItems = items
            }
            if shouldPreloadNext {
                let nextItems = await MGTVDanmakuService.shared.loadSliceIfNeeded(
                    videoId: ep.videoId,
                    clipId: ep.clipId,
                    minuteIndex: minuteIdx + 1
                )
                guard self.playbackToken == token else { return }
                if nextItems.count != self.danmakuItems.count {
                    self.danmakuItems = nextItems
                }
            }
        }
    }

    private func persistProgressIfNeeded(at seconds: Double) {
        guard abs(seconds - lastSavedHistoryTick) >= 5.0,
              let show = activeShow,
              let ep = currentEpisode else { return }
        lastSavedHistoryTick = seconds
        let record = MGTVWatchRecord(
            clipId: show.clipId,
            videoId: ep.videoId,
            title: show.title,
            episodeTitle: ep.indexLabel,
            coverURL: ep.coverURL.isEmpty ? show.coverURL : ep.coverURL,
            positionSeconds: seconds,
            durationSeconds: duration,
            updatedAt: Date(),
            platform: show.platform
        )
        MGTVDataService.shared.saveWatchProgress(record)
    }

    private func startAmbientSampler() {
        ambientTimerTask?.cancel()
        ambientTimerTask = Task { @MainActor [weak self] in
            while let self, !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 850_000_000)
                guard self.preferences.ambientLight != .off,
                      self.activeEngine == .nativeAVPlayer,
                      self.isPlaying,
                      let output = self.videoOutput else { continue }
                let t = self.avPlayer.currentTime()
                if output.hasNewPixelBuffer(forItemTime: t),
                   let buffer = output.copyPixelBuffer(forItemTime: t, itemTimeForDisplay: nil),
                   let sampled = self.extractAverageColor(from: buffer) {
                    withAnimation(.easeInOut(duration: 0.8)) {
                        self.ambientColor = sampled
                    }
                }
            }
        }
    }

    private func extractAverageColor(from pixelBuffer: CVPixelBuffer) -> Color? {
        let image = CIImage(cvPixelBuffer: pixelBuffer)
        let extent = image.extent
        guard extent.width > 0, extent.height > 0,
              let filter = CIFilter(name: "CIAreaAverage", parameters: [
                kCIInputImageKey: image,
                kCIInputExtentKey: CIVector(cgRect: extent)
              ]),
              let outputImage = filter.outputImage else { return nil }

        var bitmap = [UInt8](repeating: 0, count: 4)
        ciContext.render(
            outputImage,
            toBitmap: &bitmap,
            rowBytes: 4,
            bounds: CGRect(x: 0, y: 0, width: 1, height: 1),
            format: .RGBA8,
            colorSpace: CGColorSpaceCreateDeviceRGB()
        )
        return Color(
            red: Double(bitmap[0]) / 255.0,
            green: Double(bitmap[1]) / 255.0,
            blue: Double(bitmap[2]) / 255.0
        )
    }

    private func installHardwareStateObservers() {
        // Keep `isBuffering` and `isPlaying` synced with actual AVPlayer buffering/stall state.
        timeControlStatusCancellable = avPlayer.publisher(for: \.timeControlStatus)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] status in
                guard let self, self.activeEngine == .nativeAVPlayer else { return }
                switch status {
                case .waitingToPlayAtSpecifiedRate:
                    self.isBuffering = true
                case .playing:
                    self.isBuffering = false
                    if !self.isPlaying {
                        self.isPlaying = true
                        self.syncIdleTimer()
                    }
                case .paused:
                    self.isBuffering = false
                @unknown default:
                    break
                }
            }

        // Sync UI when phone call / Siri interrupts audio.
        audioInterruptCancellable = NotificationCenter.default
            .publisher(for: AVAudioSession.interruptionNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] note in
                guard let self,
                      let info = note.userInfo,
                      let typeRaw = info[AVAudioSessionInterruptionTypeKey] as? UInt,
                      let type = AVAudioSession.InterruptionType(rawValue: typeRaw) else { return }
                if type == .began && self.isPlaying {
                    self.pause()
                }
            }

        // Pause cleanly when AirPods / wired headphones are unplugged.
        routeChangeCancellable = NotificationCenter.default
            .publisher(for: AVAudioSession.routeChangeNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] note in
                guard let self,
                      let info = note.userInfo,
                      let reasonRaw = info[AVAudioSessionRouteChangeReasonKey] as? UInt,
                      let reason = AVAudioSession.RouteChangeReason(rawValue: reasonRaw) else { return }
                if reason == .oldDeviceUnavailable && self.isPlaying {
                    self.pause()
                    self.showToast("耳机已断开，已暂停播放")
                }
            }
    }

    private func configureAudioSession() {
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .moviePlayback, options: [.allowAirPlay])
            try session.setActive(true)
        } catch {
            // Audio session setup may fail on simulator without audio hardware.
        }
    }

    private func configureRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.play() }
            return .success
        }
        center.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.pause() }
            return .success
        }
        center.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.playNextEpisode() }
            return .success
        }
        center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let pos = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            Task { @MainActor in self?.seek(to: pos.positionTime) }
            return .success
        }
    }

    private func updateNowPlayingMetadata() {
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: currentEpisode?.title ?? activeShow?.title ?? "映多",
            MPMediaItemPropertyArtist: activeShow?.title ?? (activeShow?.platform.displayName ?? "映多"),
            MPNowPlayingInfoPropertyElapsedPlaybackTime: currentTime,
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? effectiveRate : 0.0
        ]
        if let sub = currentEpisode?.subTitle, !sub.isEmpty {
            info[MPMediaItemPropertyAlbumTitle] = sub
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }
}
