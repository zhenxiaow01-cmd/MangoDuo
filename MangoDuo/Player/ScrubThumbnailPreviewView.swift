import AVFoundation
import SwiftUI
import UIKit

/// Netflix / YouTube style floating 16:9 live video thumbnail preview window displayed
/// while dragging the seek progress bar or horizontally scrubbing across the video.
public struct ScrubThumbnailPreviewView: View {
    public let previewPlayer: AVPlayer
    public let isPreviewReady: Bool
    public let previewSeconds: Double
    public let duration: Double
    public let deltaSeconds: Double?

    public init(
        previewPlayer: AVPlayer,
        isPreviewReady: Bool,
        previewSeconds: Double,
        duration: Double,
        deltaSeconds: Double? = nil
    ) {
        self.previewPlayer = previewPlayer
        self.isPreviewReady = isPreviewReady
        self.previewSeconds = previewSeconds
        self.duration = duration
        self.deltaSeconds = deltaSeconds
    }

    public var body: some View {
        VStack(spacing: 6) {
            ZStack {
                Color.black
                if isPreviewReady {
                    ScrubPlayerLayerView(player: previewPlayer)
                } else {
                    Image(systemName: "film")
                        .font(.title2)
                        .foregroundStyle(.white.opacity(0.45))
                }
            }
            .frame(width: 168, height: 94)
            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(.white.opacity(0.32), lineWidth: 1.0)
            )
            .shadow(color: .black.opacity(0.65), radius: 12, x: 0, y: 5)

            HStack(spacing: 5) {
                Text(PlayerGestureOverlay.formatTime(previewSeconds))
                    .font(.caption.monospacedDigit().weight(.bold))
                    .foregroundStyle(.white)
                if duration > 0 {
                    Text("/ \(PlayerGestureOverlay.formatTime(duration))")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.white.opacity(0.7))
                }
                if let delta = deltaSeconds {
                    let rounded = Int(delta.rounded())
                    if rounded != 0 {
                        Text(rounded > 0 ? "+\(rounded)s" : "\(rounded)s")
                            .font(.caption2.monospacedDigit().weight(.bold))
                            .foregroundStyle(.orange)
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(.ultraThinMaterial, in: Capsule())
            .overlay(Capsule().strokeBorder(.white.opacity(0.18), lineWidth: 0.7))
        }
        .allowsHitTesting(false)
    }
}

private struct ScrubPlayerLayerView: UIViewRepresentable {
    let player: AVPlayer

    func makeUIView(context: Context) -> ScrubLayerHost {
        let view = ScrubLayerHost()
        view.backgroundColor = .black
        view.playerLayer.player = player
        view.playerLayer.videoGravity = .resizeAspectFill
        return view
    }

    func updateUIView(_ uiView: ScrubLayerHost, context: Context) {
        if uiView.playerLayer.player !== player {
            uiView.playerLayer.player = player
        }
    }
}

private final class ScrubLayerHost: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
    var playerLayer: AVPlayerLayer {
        // swiftlint:disable:next force_cast
        layer as! AVPlayerLayer
    }
}
