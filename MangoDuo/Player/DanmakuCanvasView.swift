import AVFoundation
import SwiftUI
import UIKit

/// True 120Hz ProMotion GPU-accelerated danmaku overlay powered by CoreAnimation (`CABasicAnimation`).
/// Unlike per-frame SwiftUI Canvas rendering (which re-runs CoreText every frame and jitters on HLS CMTime),
/// each bullet is rasterized ONCE to a lightweight `UILabel` and animated smoothly across the screen
/// directly on iOS's Render Server at locked 120fps with near-zero CPU usage.
public struct DanmakuCanvasView: View {
    public let items: [MGTVDanmakuItem]
    public let avPlayer: AVPlayer
    public let isUsingNativePlayer: Bool
    public let fallbackTime: Double
    public let isPlaying: Bool
    public let playbackRate: Double
    public let isEnabled: Bool
    public let fontSize: Double
    public let opacity: Double
    public let areaFraction: Double

    public init(
        items: [MGTVDanmakuItem],
        avPlayer: AVPlayer,
        isUsingNativePlayer: Bool,
        fallbackTime: Double,
        isPlaying: Bool,
        playbackRate: Double = 1.0,
        isEnabled: Bool,
        fontSize: Double,
        opacity: Double,
        areaFraction: Double
    ) {
        self.items = items
        self.avPlayer = avPlayer
        self.isUsingNativePlayer = isUsingNativePlayer
        self.fallbackTime = fallbackTime
        self.isPlaying = isPlaying
        self.playbackRate = playbackRate
        self.isEnabled = isEnabled
        self.fontSize = fontSize
        self.opacity = opacity
        self.areaFraction = areaFraction
    }

    public var body: some View {
        CoreAnimationDanmakuRepresentable(
            items: items,
            avPlayer: avPlayer,
            isUsingNativePlayer: isUsingNativePlayer,
            fallbackTime: fallbackTime,
            isPlaying: isPlaying,
            playbackRate: playbackRate,
            isEnabled: isEnabled,
            fontSize: fontSize,
            opacity: opacity,
            areaFraction: areaFraction
        )
        .allowsHitTesting(false)
    }
}

private struct CoreAnimationDanmakuRepresentable: UIViewRepresentable {
    let items: [MGTVDanmakuItem]
    let avPlayer: AVPlayer
    let isUsingNativePlayer: Bool
    let fallbackTime: Double
    let isPlaying: Bool
    let playbackRate: Double
    let isEnabled: Bool
    let fontSize: Double
    let opacity: Double
    let areaFraction: Double

    func makeUIView(context: Context) -> CoreAnimationDanmakuHostView {
        let view = CoreAnimationDanmakuHostView()
        view.backgroundColor = .clear
        view.isUserInteractionEnabled = false
        view.clipsToBounds = true
        return view
    }

    func updateUIView(_ uiView: CoreAnimationDanmakuHostView, context: Context) {
        uiView.configure(
            items: items,
            avPlayer: avPlayer,
            isUsingNativePlayer: isUsingNativePlayer,
            fallbackTime: fallbackTime,
            isPlaying: isPlaying,
            playbackRate: playbackRate,
            isEnabled: isEnabled,
            fontSize: fontSize,
            opacity: opacity,
            areaFraction: areaFraction
        )
    }

    static func dismantleUIView(_ uiView: CoreAnimationDanmakuHostView, coordinator: ()) {
        uiView.teardown()
    }
}

/// CoreAnimation Render-Server danmaku container view.
final class CoreAnimationDanmakuHostView: UIView {
    private var items: [MGTVDanmakuItem] = []
    private weak var avPlayer: AVPlayer?
    private var isUsingNativePlayer: Bool = true
    private var fallbackTime: Double = 0
    private var isPlayingState: Bool = false
    private var isEnabledState: Bool = true
    private var playbackRate: Double = 1.0
    private var fontSize: Double = 16
    private var bulletOpacity: Double = 0.85
    private var areaFraction: Double = 0.45

    private var emitterTimer: Timer?
    private var lastCheckedVideoTime: Double = -1
    private var emittedIDs: Set<String> = []
    private var laneFreeMediaTime: [CFTimeInterval] = []
    private var isLayerPaused: Bool = false
    private var cachedSignature: String = ""

    override init(frame: CGRect) {
        super.init(frame: frame)
        startEmitterLoop()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        startEmitterLoop()
    }

    deinit {
        emitterTimer?.invalidate()
    }

    func teardown() {
        emitterTimer?.invalidate()
        emitterTimer = nil
        clearAllBullets()
    }

    func configure(
        items: [MGTVDanmakuItem],
        avPlayer: AVPlayer,
        isUsingNativePlayer: Bool,
        fallbackTime: Double,
        isPlaying: Bool,
        playbackRate: Double,
        isEnabled: Bool,
        fontSize: Double,
        opacity: Double,
        areaFraction: Double
    ) {
        self.avPlayer = avPlayer
        self.isUsingNativePlayer = isUsingNativePlayer
        self.fallbackTime = fallbackTime
        self.fontSize = fontSize
        self.bulletOpacity = opacity
        self.areaFraction = areaFraction
        self.playbackRate = max(0.5, playbackRate)

        let newSig = "\(items.count)-\(items.first?.id ?? "")-\(items.last?.id ?? "")"
        if newSig != cachedSignature {
            let wasEmpty = self.items.isEmpty
            self.items = items
            self.cachedSignature = newSig
            if items.isEmpty {
                clearAllBullets()
            } else if wasEmpty {
                emittedIDs.removeAll()
                lastCheckedVideoTime = -1
            }
        }

        if isEnabledState != isEnabled {
            isEnabledState = isEnabled
            if !isEnabled {
                clearAllBullets()
            } else {
                lastCheckedVideoTime = -1
            }
        }

        isHidden = !isEnabled
        if isPlayingState != isPlaying {
            isPlayingState = isPlaying
            updateLayerPauseState(paused: !isPlaying)
        } else if isPlaying && !isLayerPaused {
            let targetSpeed = Float(self.playbackRate)
            if abs(layer.speed - targetSpeed) > 0.05 {
                // Anchor CAMediaTiming before updating `layer.speed` so active bullets smoothly
                // change velocity instead of teleporting backward/forward.
                let now = CACurrentMediaTime()
                let currentLocalTime = layer.convertTime(now, from: nil)
                layer.beginTime = now
                layer.timeOffset = currentLocalTime
                layer.speed = targetSpeed
            }
        }
    }

    private func startEmitterLoop() {
        emitterTimer?.invalidate()
        // Lightweight 8Hz emitter ONLY spawns newly arriving bullets; actual motion is 100% 120Hz GPU CoreAnimation!
        emitterTimer = Timer.scheduledTimer(withTimeInterval: 0.125, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.emitBulletsForCurrentTime()
            }
        }
    }

    private func currentPlaybackSeconds() -> Double {
        if isUsingNativePlayer, let player = avPlayer {
            let s = player.currentTime().seconds
            if s.isFinite && s >= 0 { return s }
        }
        return fallbackTime
    }

    private func emitBulletsForCurrentTime() {
        guard isEnabledState, isPlayingState, !items.isEmpty, bounds.width > 40, bounds.height > 40 else { return }

        let nowVideoTime = currentPlaybackSeconds()

        // Detect seek (backward or big jump > 2.5s): clear stale bullets & re-sync cleanly.
        if lastCheckedVideoTime >= 0 && (nowVideoTime < lastCheckedVideoTime - 0.5 || nowVideoTime > lastCheckedVideoTime + 2.5) {
            clearAllBullets()
            lastCheckedVideoTime = max(0, nowVideoTime - 0.15)
        }

        let windowStart = lastCheckedVideoTime < 0 ? max(0, nowVideoTime - 0.4) : lastCheckedVideoTime
        let windowEnd = nowVideoTime + 0.12
        lastCheckedVideoTime = windowEnd

        guard windowEnd >= windowStart else { return }

        // Binary search for first bullet >= windowStart
        var lo = 0
        var hi = items.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if items[mid].timeSeconds < windowStart {
                lo = mid + 1
            } else {
                hi = mid
            }
        }

        let usableHeight = max(bounds.height * areaFraction, 64)
        let laneHeight = CGFloat(fontSize) + 12
        let laneCount = max(1, Int(usableHeight / laneHeight))
        if laneFreeMediaTime.count != laneCount {
            laneFreeMediaTime = Array(repeating: 0, count: laneCount)
        }

        let nowMedia = CACurrentMediaTime()
        var spawnedThisTick = 0
        var idx = lo
        while idx < items.count && spawnedThisTick < 5 {
            let item = items[idx]
            if item.timeSeconds > windowEnd { break }
            idx += 1

            guard !emittedIDs.contains(item.id) else { continue }
            guard let lane = pickAvailableLane(nowMedia: nowMedia) else { continue }

            emittedIDs.insert(item.id)
            if emittedIDs.count > 600 {
                emittedIDs.removeAll(keepingCapacity: true)
            }
            spawnBullet(item: item, lane: lane, laneHeight: laneHeight, nowMedia: nowMedia)
            spawnedThisTick += 1
        }
    }

    private func pickAvailableLane(nowMedia: CFTimeInterval) -> Int? {
        for i in 0..<laneFreeMediaTime.count {
            if nowMedia >= laneFreeMediaTime[i] {
                return i
            }
        }
        return nil
    }

    private func spawnBullet(item: MGTVDanmakuItem, lane: Int, laneHeight: CGFloat, nowMedia: CFTimeInterval) {
        let label = UILabel()
        label.text = item.content
        label.font = .systemFont(ofSize: CGFloat(fontSize), weight: .semibold)
        label.textColor = UIColor(hexString: item.colorHex) ?? .white
        label.alpha = CGFloat(bulletOpacity)
        label.shadowColor = UIColor.black.withAlphaComponent(0.85)
        label.shadowOffset = CGSize(width: 1, height: 1)
        label.sizeToFit()

        let textW = ceil(label.bounds.width)
        let textH = ceil(label.bounds.height)
        let startX = bounds.width + textW / 2 + 12
        let endX = -textW / 2 - 16
        let centerY = 12 + CGFloat(lane) * laneHeight + textH / 2

        label.bounds = CGRect(x: 0, y: 0, width: textW, height: textH)
        label.center = CGPoint(x: startX, y: centerY)
        label.layer.shouldRasterize = true
        label.layer.rasterizationScale = window?.screen.scale ?? 3.0
        addSubview(label)

        // Constant visual speed regardless of screen width (outer screen vs unfolded 890pt screen!)
        let totalDistance = Double(startX - endX)
        let pixelsPerSecond = 118.0 + min(Double(item.content.count) * 2.2, 42.0)
        let duration = max(4.8, min(11.0, totalDistance / pixelsPerSecond))

        // Lock this lane until the tail of this bullet has safely cleared the right edge + padding.
        let clearTime = (Double(textW) + 46.0) / pixelsPerSecond
        laneFreeMediaTime[lane] = nowMedia + clearTime / max(playbackRate, 0.5)

        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak label] in
            label?.removeFromSuperview()
        }
        let anim = CABasicAnimation(keyPath: "position.x")
        anim.fromValue = startX
        anim.toValue = endX
        anim.duration = duration
        anim.timingFunction = CAMediaTimingFunction(name: .linear)
        anim.isRemovedOnCompletion = false
        anim.fillMode = .forwards
        label.layer.add(anim, forKey: "danmakuMove")
        CATransaction.commit()
    }

    private func updateLayerPauseState(paused: Bool) {
        if paused && !isLayerPaused {
            let pausedTime = layer.convertTime(CACurrentMediaTime(), from: nil)
            layer.speed = 0.0
            layer.timeOffset = pausedTime
            isLayerPaused = true
        } else if !paused && isLayerPaused {
            let pausedTime = layer.timeOffset
            layer.speed = Float(playbackRate)
            layer.timeOffset = 0.0
            layer.beginTime = 0.0
            let timeSincePause = layer.convertTime(CACurrentMediaTime(), from: nil) - pausedTime
            layer.beginTime = timeSincePause
            isLayerPaused = false
        }
    }

    private func clearAllBullets() {
        for sub in subviews {
            sub.layer.removeAllAnimations()
            sub.removeFromSuperview()
        }
        emittedIDs.removeAll()
        laneFreeMediaTime = Array(repeating: 0, count: laneFreeMediaTime.count)
    }
}

private extension UIColor {
    convenience init?(hexString: String) {
        let cleaned = hexString.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        guard cleaned.count == 6, let intVal = UInt64(cleaned, radix: 16) else { return nil }
        let r = CGFloat((intVal >> 16) & 0xFF) / 255.0
        let g = CGFloat((intVal >> 8) & 0xFF) / 255.0
        let b = CGFloat(intVal & 0xFF) / 255.0
        self.init(red: r, green: g, blue: b, alpha: 1.0)
    }
}
