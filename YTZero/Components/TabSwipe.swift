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
                if current is UISlider || current is UITextField || current is ScrubArea { return false }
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
    enum Move { case up, down, top }

    /// Receives every change of direction, and when a page has arrived at its top. Tells whether a hidden bar comes back for it.
    let changed: (Move) -> Bool

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        /// The turning point the distance is measured from.
        var start: Double = 0
        var changed: (Move) -> Bool = { _ in false }
        /// The page under the finger.
        private(set) weak var page: UIScrollView?
        private var observation: NSKeyValueObservation?

        /// Never stands in the way of anything else, and notes the page that scrolls.
        func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            if let view = other.view as? UIScrollView, other === view.panGestureRecognizer, view.contentSize.height > view.bounds.height, view !== page { watch(view) }
            return true
        }

        /// How far a page is scrolled below its top.
        func depth(_ view: UIScrollView) -> Double { view.contentOffset.y + view.adjustedContentInset.top }

        /// Notices the way to the top without a finger as well, for example after a tap on the status bar.
        private func watch(_ view: UIScrollView) {
            page = view
            observation = view.observe(\.contentOffset) { [weak self] view, _ in
                MainActor.assumeIsolated {
                    guard let self, self.depth(view) < 1 else { return }
                    // Not in the middle of the layout this may come from.
                    Task {
                        guard self.changed(.top) else { return }
                        // The returning bar covers the beginning of the page, so the page follows.
                        try? await Task.sleep(for: .milliseconds(320))
                        if !view.isTracking, self.depth(view) > 0, self.depth(view) < 120 { view.setContentOffset(CGPoint(x: view.contentOffset.x, y: -view.adjustedContentInset.top), animated: true) }
                    }
                }
            }
        }
    }

    /// Creates the delegate.
    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    /// Creates a recognizer that lets all touches through.
    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.cancelsTouchesInView = false
        pan.delegate = context.coordinator
        context.coordinator.changed = changed
        return pan
    }

    /// Takes over the current action.
    func updateUIGestureRecognizer(_ pan: UIPanGestureRecognizer, context: Context) { context.coordinator.changed = changed }

    /// Reports a direction once the finger has moved far enough in it.
    func handleUIGestureRecognizerAction(_ pan: UIPanGestureRecognizer, context: Context) {
        let moved = pan.translation(in: pan.view), watcher = context.coordinator
        if pan.state == .began { watcher.start = 0 }
        guard pan.state == .changed, abs(moved.y) > abs(moved.x) else { return }
        let distance = moved.y - watcher.start
        guard abs(distance) > 16 else { return }
        watcher.start = moved.y
        // Near the top there is nothing to gain, and the page would jump back and forth.
        if distance > 0 { _ = changed(.up) } else if let page = watcher.page, page.isTracking, watcher.depth(page) > 120 { _ = changed(.down) }
    }
}
