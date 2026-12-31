import AVFoundation
import AVKit
import SwiftUI

/// A view whose backing layer shows the player.
final class PlayerLayerView: UIView {
    override static var layerClass: AnyClass { AVPlayerLayer.self }
    var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }

    /// Takes over a new size at once. The layer would zoom into it by itself otherwise.
    override func layoutSubviews() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        super.layoutSubviews()
        playerLayer.removeAllAnimations()
        for part in playerLayer.sublayers ?? [] { part.removeAllAnimations() }
        CATransaction.commit()
    }
}

/// Hosts the one shared player view. Picture in Picture is bound to its layer, so the view moves
/// between the mini player and the full player instead of being created twice.
struct PlayerSurface: UIViewRepresentable {
    let surface: PlayerLayerView
    let active: Bool

    /// Creates the empty container.
    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .black
        view.clipsToBounds = true
        view.isUserInteractionEnabled = false
        return view
    }

    /// Takes the shared view over while this container is the active one.
    func updateUIView(_ container: UIView, context: Context) {
        guard active, surface.superview !== container else { return }
        surface.removeFromSuperview()
        surface.frame = container.bounds
        surface.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        container.addSubview(surface)
        surface.layoutIfNeeded()
    }
}

/// The system button that picks an AirPlay target.
struct AirPlayButton: UIViewRepresentable {
    /// Creates the route picker.
    func makeUIView(context: Context) -> AVRoutePickerView {
        let view = AVRoutePickerView()
        view.prioritizesVideoDevices = true
        view.tintColor = .white
        view.activeTintColor = .systemRed
        return view
    }

    /// Nothing to update.
    func updateUIView(_ view: AVRoutePickerView, context: Context) {}
}
