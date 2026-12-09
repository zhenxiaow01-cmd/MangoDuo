import AVFoundation
import AVKit
import SwiftUI
import UIKit

/// Native AVPlayer surface backed by AVPlayerLayer + AVPictureInPictureController
/// so folding/unfolding iPhone Duo smoothly resizes the video without recreating the player.
public struct NativeAVPlayerView: UIViewRepresentable {
    public let player: AVPlayer
    public let aspectPreference: VideoAspectPreference
    public let onPiPControllerReady: (AVPictureInPictureController?) -> Void

    public init(
        player: AVPlayer,
        aspectPreference: VideoAspectPreference,
        onPiPControllerReady: @escaping (AVPictureInPictureController?) -> Void
    ) {
        self.player = player
        self.aspectPreference = aspectPreference
        self.onPiPControllerReady = onPiPControllerReady
    }

    public func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    public func makeUIView(context: Context) -> PlayerLayerHostView {
        let view = PlayerLayerHostView()
        view.backgroundColor = .clear
        view.playerLayer.player = player
        view.playerLayer.videoGravity = aspectPreference == .fill ? .resizeAspectFill : .resizeAspect

        if AVPictureInPictureController.isPictureInPictureSupported() {
            let pip = AVPictureInPictureController(playerLayer: view.playerLayer)
            pip?.canStartPictureInPictureAutomaticallyFromInline = true
            context.coordinator.pipController = pip
            onPiPControllerReady(pip)
        } else {
            onPiPControllerReady(nil)
        }
        return view
    }

    public func updateUIView(_ uiView: PlayerLayerHostView, context: Context) {
        if uiView.playerLayer.player !== player {
            uiView.playerLayer.player = player
        }
        let targetGravity: AVLayerVideoGravity = aspectPreference == .fill ? .resizeAspectFill : .resizeAspect
        if uiView.playerLayer.videoGravity != targetGravity {
            uiView.playerLayer.videoGravity = targetGravity
        }
    }

    public final class Coordinator {
        var pipController: AVPictureInPictureController?
    }
}

public final class PlayerLayerHostView: UIView {
    public override class var layerClass: AnyClass { AVPlayerLayer.self }

    public var playerLayer: AVPlayerLayer {
        // swiftlint:disable:next force_cast
        layer as! AVPlayerLayer
    }
}

/// Native AirPlay route picker button embeddable inside SwiftUI player toolbars.
public struct AirPlayRoutePickerButton: UIViewRepresentable {
    public init() {}

    public func makeUIView(context: Context) -> AVRoutePickerView {
        let picker = AVRoutePickerView()
        picker.tintColor = .white
        picker.activeTintColor = UIColor(red: 1.0, green: 0.45, blue: 0.09, alpha: 1.0)
        picker.prioritizesVideoDevices = true
        return picker
    }

    public func updateUIView(_ uiView: AVRoutePickerView, context: Context) {}
}
