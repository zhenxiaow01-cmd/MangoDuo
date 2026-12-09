import SwiftUI

/// 120Hz-capable SwiftUI Canvas danmaku overlay synchronized with `PlaybackSessionStore.currentTime`.
public struct DanmakuCanvasView: View {
    public let items: [MGTVDanmakuItem]
    public let currentTime: Double
    public let isEnabled: Bool
    public let fontSize: Double
    public let opacity: Double
    public let areaFraction: Double

    public init(
        items: [MGTVDanmakuItem],
        currentTime: Double,
        isEnabled: Bool,
        fontSize: Double,
        opacity: Double,
        areaFraction: Double
    ) {
        self.items = items
        self.currentTime = currentTime
        self.isEnabled = isEnabled
        self.fontSize = fontSize
        self.opacity = opacity
        self.areaFraction = areaFraction
    }

    public var body: some View {
        if isEnabled && !items.isEmpty {
            TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { _ in
                Canvas { context, size in
                    let usableHeight = max(size.height * areaFraction, 60)
                    let laneHeight = CGFloat(fontSize) + 12
                    let laneCount = max(1, Int(usableHeight / laneHeight))
                    let scheduler = DanmakuScheduler(items: items, displayDuration: 7.5, laneCount: laneCount)
                    let active = scheduler.activeItems(at: currentTime)

                    for bullet in active {
                        let y = 12 + CGFloat(bullet.lane) * laneHeight
                        let estimatedTextWidth = CGFloat(bullet.content.count) * CGFloat(fontSize) * 0.95 + 24
                        let totalTravel = size.width + estimatedTextWidth
                        let x = size.width - CGFloat(bullet.progress) * totalTravel

                        let textColor = Color(hex: bullet.colorHex) ?? .white
                        let shadowText = Text(bullet.content)
                            .font(.system(size: fontSize, weight: .semibold))
                            .foregroundStyle(Color.black.opacity(opacity * 0.8))
                        let mainText = Text(bullet.content)
                            .font(.system(size: fontSize, weight: .semibold))
                            .foregroundStyle(textColor.opacity(opacity))

                        context.draw(shadowText, at: CGPoint(x: x + 1, y: y + 1), anchor: .topLeading)
                        context.draw(mainText, at: CGPoint(x: x, y: y), anchor: .topLeading)
                    }
                }
            }
            .allowsHitTesting(false)
        }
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
