import AVFoundation
import SwiftUI

/// True 120Hz ProMotion SwiftUI Canvas danmaku renderer:
/// - Reads live sub-millisecond playback clock directly from `AVPlayer.currentTime()` every display frame
///   (eliminating the 0.5s 2fps stutter from periodic observers!)
/// - Caches the pre-scheduled `DanmakuScheduler` so bullets NEVER jump vertically or re-sort per frame.
public struct DanmakuCanvasView: View {
    public let items: [MGTVDanmakuItem]
    public let avPlayer: AVPlayer
    public let isUsingNativePlayer: Bool
    public let fallbackTime: Double
    public let isPlaying: Bool
    public let isEnabled: Bool
    public let fontSize: Double
    public let opacity: Double
    public let areaFraction: Double

    @State private var cachedScheduler = DanmakuScheduler(items: [], displayDuration: 8.0, laneCount: 6)
    @State private var cachedLaneCount: Int = 6
    @State private var cachedItemCount: Int = 0
    @State private var cachedLastItemID: String = ""

    public init(
        items: [MGTVDanmakuItem],
        avPlayer: AVPlayer,
        isUsingNativePlayer: Bool,
        fallbackTime: Double,
        isPlaying: Bool,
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
        self.isEnabled = isEnabled
        self.fontSize = fontSize
        self.opacity = opacity
        self.areaFraction = areaFraction
    }

    public var body: some View {
        if isEnabled && !items.isEmpty {
            GeometryReader { geo in
                let usableHeight = max(geo.size.height * areaFraction, 64)
                let laneHeight = CGFloat(fontSize) + 12
                let targetLanes = max(1, Int(usableHeight / laneHeight))

                TimelineView(.animation(paused: !isPlaying)) { _ in
                    Canvas(opaque: false, colorMode: .nonLinear, rendersAsynchronously: true) { context, size in
                        let liveTime = livePlaybackSeconds()
                        let active = cachedScheduler.activeItems(at: liveTime)
                        guard !active.isEmpty else { return }

                        for bullet in active {
                            let y = 12 + CGFloat(bullet.lane) * laneHeight
                            let textColor = Color(hex: bullet.colorHex) ?? .white

                            let mainText = Text(bullet.content)
                                .font(.system(size: fontSize, weight: .semibold))
                                .foregroundStyle(textColor.opacity(opacity))
                            let resolvedMain = context.resolve(mainText)
                            let textWidth = resolvedMain.measure(in: CGSize(width: 1200, height: laneHeight)).width

                            let totalTravel = size.width + textWidth + 32
                            let x = size.width + 16 - CGFloat(bullet.progress) * totalTravel

                            let shadowText = Text(bullet.content)
                                .font(.system(size: fontSize, weight: .semibold))
                                .foregroundStyle(Color.black.opacity(opacity * 0.78))
                            let resolvedShadow = context.resolve(shadowText)

                            context.draw(resolvedShadow, at: CGPoint(x: x + 1.2, y: y + 1.2), anchor: .topLeading)
                            context.draw(resolvedMain, at: CGPoint(x: x, y: y), anchor: .topLeading)
                        }
                    }
                }
                .onAppear {
                    rebuildScheduleIfNeeded(lanes: targetLanes)
                }
                .onChange(of: items.count) { _, _ in
                    rebuildScheduleIfNeeded(lanes: targetLanes)
                }
                .onChange(of: items.last?.id ?? "") { _, _ in
                    rebuildScheduleIfNeeded(lanes: targetLanes)
                }
                .onChange(of: targetLanes) { _, newLanes in
                    rebuildScheduleIfNeeded(lanes: newLanes)
                }
            }
            .allowsHitTesting(false)
        }
    }

    private func livePlaybackSeconds() -> Double {
        if isUsingNativePlayer {
            let sec = avPlayer.currentTime().seconds
            if sec.isFinite && sec >= 0 {
                return sec
            }
        }
        return fallbackTime
    }

    private func rebuildScheduleIfNeeded(lanes: Int) {
        let lastID = items.last?.id ?? ""
        guard lanes != cachedLaneCount || items.count != cachedItemCount || lastID != cachedLastItemID else {
            return
        }
        cachedLaneCount = lanes
        cachedItemCount = items.count
        cachedLastItemID = lastID
        cachedScheduler = DanmakuScheduler(items: items, displayDuration: 8.2, laneCount: lanes)
    }
}

private extension Color {
    init?(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        guard cleaned.count == 6, let intVal = UInt64(cleaned, radix: 16) else { return nil }
        let r = Double((intVal >> 16) & 0xFF) / 255.0
        let g = Double((intVal >> 8) & 0xFF) / 255.0
        let b = Double(intVal & 0xFF) / 255.0
        self.init(red: r, green: g, blue: b)
    }
}
