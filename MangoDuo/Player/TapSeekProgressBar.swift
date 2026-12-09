import SwiftUI
import UIKit

/// Custom tap-anywhere-to-seek + smooth drag progress bar replacing iOS's default `Slider`
/// (which ignores direct track taps). Works identically on the player bottom bar and tabletop deck.
public struct TapSeekProgressBar: View {
    public let currentTime: Double
    public let duration: Double
    public let trackHeight: CGFloat
    public let onScrubbingChanged: (Bool, Double) -> Void
    public let onCommitSeek: (Double) -> Void

    @State private var isInteracting: Bool = false
    @State private var dragFraction: Double = 0

    private let impactHaptic = UIImpactFeedbackGenerator(style: .light)

    public init(
        currentTime: Double,
        duration: Double,
        trackHeight: CGFloat = 4.5,
        onScrubbingChanged: @escaping (Bool, Double) -> Void = { _, _ in },
        onCommitSeek: @escaping (Double) -> Void
    ) {
        self.currentTime = currentTime
        self.duration = duration
        self.trackHeight = trackHeight
        self.onScrubbingChanged = onScrubbingChanged
        self.onCommitSeek = onCommitSeek
    }

    public var body: some View {
        let safeDuration = max(duration, 1)
        let displayedFraction: Double = isInteracting
            ? dragFraction
            : min(max(currentTime / safeDuration, 0), 1)
        let activeHeight = isInteracting ? trackHeight + 2.5 : trackHeight
        let thumbDiameter: CGFloat = isInteracting ? 16 : 12

        GeometryReader { geo in
            let width = max(geo.size.width, 1)
            let fillWidth = max(0, min(width, width * displayedFraction))

            ZStack(alignment: .leading) {
                // Background track
                Capsule()
                    .fill(Color.white.opacity(0.24))
                    .frame(height: activeHeight)

                // Filled progress track
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: [Color(red: 1.0, green: 0.62, blue: 0.16), Color.orange],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: fillWidth, height: activeHeight)

                // Thumb indicator
                Circle()
                    .fill(.white)
                    .shadow(color: .black.opacity(0.45), radius: 3, x: 0, y: 1)
                    .frame(width: thumbDiameter, height: thumbDiameter)
                    .offset(x: max(0, min(width - thumbDiameter, fillWidth - thumbDiameter / 2)))
            }
            .frame(height: 30)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let fraction = min(max(Double(value.location.x / width), 0), 1)
                        if !isInteracting {
                            isInteracting = true
                            impactHaptic.prepare()
                        }
                        dragFraction = fraction
                        onScrubbingChanged(true, fraction * safeDuration)
                    }
                    .onEnded { value in
                        let fraction = min(max(Double(value.location.x / width), 0), 1)
                        let targetSeconds = fraction * safeDuration
                        dragFraction = fraction
                        isInteracting = false
                        impactHaptic.impactOccurred()
                        onScrubbingChanged(false, targetSeconds)
                        onCommitSeek(targetSeconds)
                    }
            )
            .animation(.easeOut(duration: 0.12), value: isInteracting)
        }
        .frame(height: 30)
    }
}
