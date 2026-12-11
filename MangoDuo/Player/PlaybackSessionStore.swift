import AVFoundation
import AVKit
import Combine
import CoreImage
import MediaPlayer
import SwiftUI
import UIKit
import WebKit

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
    @Published public var danmakuItems: [MGTVDanmakuItem] = []

    @Published public var resolvedPlayback: MGTVResolvedPlayback? = nil
    @Published public var selectedStream: MGTVStreamOption? = nil
    @Published public var activeEngine: ActivePlaybackEngine = .nativeAVPlayer
    @Published public var isPresentingPlayer: Bool = false
    @Published public var isMinimizedMiniPlayer: Bool = false

    @Published public var isPlaying: Bool = false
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

    public let avPlayer = AVPlayer()
    public let webPlayerController = CleanWebKitPlayerController()
    public var preferences: PlayerUserPreferences

    private var timeObserverToken: Any?
    private var itemStatusCancellable: AnyCancellable?
    private var didPlayToEndCancellable: AnyCancellable?
    private var activeLoadTask: Task<Void, Never>?
    private var playbackToken = UUID()
    private var episodesPage: Int = 1
    private var fallbackWatchdogTask: Task<Void, Never>?
    private var fallbackStreamQueue: [MGTVStreamOption] = []
    private var nextEpisodeCountdownTask: Task<Void, Never>?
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
                page: 1
            )
            guard !Task.isCancelled, self.playbackToken == token else { return }

            if !pageResult.episodes.isEmpty {
                self.episodes = pageResult.episodes
                self.hasMoreEpisodes = pageResult.hasMore
                let target = pageResult.episodes.first(where: { $0.videoId == show.videoId }) ?? pageResult.episodes[0]
                await self.playEpisode(target, startAt: resumeSeconds)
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
                    isTrailer: false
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
            page: 1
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
            page: nextPage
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

        let resolved = await MGTVDataService.shared.resolvePlayback(
            clipId: episode.clipId,
            videoId: episode.videoId,
            title: episode.displayTitle
        )
        guard !Task.isCancelled, self.playbackToken == token else { return }
        self.resolvedPlayback = resolved

        // Load comments and initial danmaku slices (current + next minute) concurrently.
        Task {
            let loadedComments = await MGTVDataService.shared.fetchComments(videoId: episode.videoId)
            guard self.playbackToken == token else { return }
            self.comments = loadedComments
        }
        Task {
            let initialSlice = max(0, Int(seconds / 60))
            let items = await MGTVDanmakuService.shared.loadSliceIfNeeded(
                videoId: episode.videoId,
                clipId: episode.clipId,
                minuteIndex: initialSlice
            )
            guard self.playbackToken == token else { return }
            self.danmakuItems = items
            if Int(seconds) % 60 >= 35 {
                let nextItems = await MGTVDanmakuService.shared.loadSliceIfNeeded(
                    videoId: episode.videoId,
                    clipId: episode.clipId,
                    minuteIndex: initialSlice + 1
                )
                guard self.playbackToken == token else { return }
                self.danmakuItems = nextItems
            }
        }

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

    public func switchQuality(_ stream: MGTVStreamOption) {
        guard let resolved = resolvedPlayback else { return }
        if stream.isVIPLocked {
            showToast("该清晰度需先在「设置」登录芒果 VIP 账号")
            return
        }
        let resume = currentTime
        selectedStream = stream
        preferences.preferredQualityName = stream.qualityName
        if stream.isDRM {
            activateWebKitFallback(urlString: resolved.webPageURL, startAt: resume)
        } else {
            startNativeAVPlayer(stream: stream, headers: resolved.headers, startAt: resume, allowFallback: true, webURL: resolved.webPageURL)
        }
        showToast("已切换并记住清晰度：\(stream.qualityName)")
    }

    private func orderedNativeStreams(from resolved: MGTVResolvedPlayback) -> [MGTVStreamOption] {
        let unlocked = resolved.streams.filter { !$0.isDRM && !$0.isVIPLocked && !$0.url.isEmpty }
        guard !unlocked.isEmpty else { return [] }
        let pref = preferences.preferredQualityName
        if pref != "自动最高", let idx = unlocked.firstIndex(where: { $0.qualityName == pref || $0.qualityName.contains(pref) }) {
            var reordered = [unlocked[idx]]
            for (i, item) in unlocked.enumerated() where i != idx {
                reordered.append(item)
            }
            return reordered
        }
        return unlocked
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
            UIApplication.shared.isIdleTimerDisabled = false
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
        syncIdleTimer()
    }

    /// Prevents screen dimming & auto-lock while video is actively playing in full player view.
    private func syncIdleTimer() {
        UIApplication.shared.isIdleTimerDisabled = (isPlaying && isPresentingPlayer)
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
                guard let self, self.preferences.autoPlayNextEpisode else { return }
                self.playNextEpisode()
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
                guard let self else { return }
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
                guard let self, !Task.isCancelled else { return }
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

        // 2. Show Netflix "即将播放下一集" 5s countdown near outro (or configured skipOutroSeconds).
        guard preferences.autoPlayNextEpisode,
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
            episodeTitle: ep.title,
            coverURL: ep.coverURL.isEmpty ? show.coverURL : ep.coverURL,
            positionSeconds: seconds,
            durationSeconds: duration,
            updatedAt: Date()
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
            MPMediaItemPropertyTitle: currentEpisode?.title ?? activeShow?.title ?? "芒多",
            MPMediaItemPropertyArtist: activeShow?.title ?? "芒果TV",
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
