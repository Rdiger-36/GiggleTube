import SwiftUI
import UIKit

/// Recognizes a sideways swipe without taking it away from shelves that scroll sideways themselves.
struct SidewaysPan: UIGestureRecognizerRepresentable {
    let isEnabled: Bool
    /// Leaves swipes on the rows of a list alone, because they reveal a button there.
    var sparesRows = false
    let changed: (Double) -> Void
    /// Receives the distance and the speed at the end. A cancelled swipe reports zero for both.
    let ended: (Double, Double) -> Void

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var sparesRows = false

        /// Begins only for a clearly horizontal movement outside of a horizontal scroll view.
        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard let pan = recognizer as? UIPanGestureRecognizer, let view = pan.view else { return false }
            let speed = pan.velocity(in: view)
            guard abs(speed.x) > abs(speed.y) * 1.6 else { return false }
            var hit = view.hitTest(pan.location(in: view), with: nil)
            while let current = hit {
                if let scroll = current as? UIScrollView, scroll.isScrollEnabled, scroll.contentSize.width > scroll.bounds.width + 1 { return false }
                if current is UISlider || current is UITextField { return false }
                if sparesRows, current is UICollectionViewCell || current is UITableViewCell { return false }
                hit = current.superview
            }
            return true
        }

        /// Lets a vertical list go on scrolling next to the swipe. Everything else gives way,
        /// otherwise the button under the finger would open its video at the end of the swipe.
        func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            other.view is UIScrollView
        }
    }

    /// Creates the delegate.
    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    /// Creates the recognizer.
    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.maximumNumberOfTouches = 1
        pan.delegate = context.coordinator
        context.coordinator.sparesRows = sparesRows
        return pan
    }

    /// Switches the recognizer on and off.
    func updateUIGestureRecognizer(_ pan: UIPanGestureRecognizer, context: Context) {
        pan.isEnabled = isEnabled
        context.coordinator.sparesRows = sparesRows
    }

    /// Reports the movement.
    func handleUIGestureRecognizerAction(_ pan: UIPanGestureRecognizer, context: Context) {
        let distance = pan.translation(in: pan.view).x
        switch pan.state {
        case .changed: changed(distance)
        case .ended: ended(distance, pan.velocity(in: pan.view).x)
        case .cancelled, .failed: ended(0, 0)
        default: break
        }
    }
}

/// Watches in which direction a page is scrolled, without taking part in the gesture.
struct ScrollDirection: UIGestureRecognizerRepresentable {
    /// Receives true when the finger moves down, which scrolls the page up.
    let changed: (Bool) -> Void

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        /// The turning point the distance is measured from.
        var start: Double = 0

        /// Never stands in the way of anything else.
        func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
    }

    /// Creates the delegate.
    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    /// Creates a recognizer that lets all touches through.
    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.cancelsTouchesInView = false
        pan.delegate = context.coordinator
        return pan
    }

    /// Reports a direction once the finger has moved far enough in it.
    func handleUIGestureRecognizerAction(_ pan: UIPanGestureRecognizer, context: Context) {
        let moved = pan.translation(in: pan.view)
        if pan.state == .began { context.coordinator.start = 0 }
        guard pan.state == .changed, abs(moved.y) > abs(moved.x) else { return }
        let distance = moved.y - context.coordinator.start
        guard abs(distance) > 16 else { return }
        context.coordinator.start = moved.y
        changed(distance > 0)
    }
}
