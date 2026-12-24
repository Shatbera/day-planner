import SwiftUI
import UIKit

/// Keeps normal button taps and scroll gestures, taking over only after a deliberate hold.
struct TimelineBlockDragArea<Content: View>: UIViewControllerRepresentable {
    @Environment(\.colorScheme) private var colorScheme
    let canvasBottom: CGFloat
    let onChanged: (TimelineDrag) -> Void
    let onEnded: (TimelineDrag) -> Void
    let onCancelled: () -> Void
    @ViewBuilder var content: () -> Content

    func makeUIViewController(context: Context) -> BlockController {
        let controller = BlockController(content: content(), colorScheme: colorScheme)
        context.coordinator.install(on: controller.view)
        return controller
    }

    func updateUIViewController(_ controller: BlockController, context: Context) {
        context.coordinator.parent = self
        controller.update(content: content(), colorScheme: colorScheme)
    }

    static func dismantleUIViewController(_ controller: BlockController, coordinator: Coordinator) {
        coordinator.stop()
    }

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    // Keep the recognizer on a stable UIKit container, outside SwiftUI's own gesture host.
    final class BlockController: UIViewController {
        private let host: UIHostingController<Content>

        init(content: Content, colorScheme: ColorScheme) {
            host = UIHostingController(rootView: content)
            host.safeAreaRegions = []
            super.init(nibName: nil, bundle: nil)
            update(content: content, colorScheme: colorScheme)
        }

        func update(content: Content, colorScheme: ColorScheme) {
            // A nested host can retain old native traits after a background appearance change.
            host.overrideUserInterfaceStyle = colorScheme == .dark ? .dark : .light
            host.rootView = content
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("Use init(content:)") }

        override func viewDidLoad() {
            super.viewDidLoad()
            view.backgroundColor = .clear
            host.view.backgroundColor = .clear
            addChild(host)
            host.view.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(host.view)
            NSLayoutConstraint.activate([
                host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
                host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
                host.view.topAnchor.constraint(equalTo: view.topAnchor),
                host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor)
            ])
            host.didMove(toParent: self)
        }
    }

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var parent: TimelineBlockDragArea
        private weak var activeGesture: UIGestureRecognizer?
        private weak var scrollView: UIScrollView?
        private var originY: CGFloat?
        private var hasMoved = false
        private var displayLink: CADisplayLink?

        init(parent: TimelineBlockDragArea) { self.parent = parent }

        func install(on view: UIView) {
            let gesture = UILongPressGestureRecognizer(target: self, action: #selector(handleDrag(_:)))
            gesture.minimumPressDuration = 0.45
            gesture.allowableMovement = 10
            gesture.delegate = self
            view.addGestureRecognizer(gesture)
            NotificationCenter.default.addObserver(
                self, selector: #selector(cancel), name: UIApplication.willResignActiveNotification, object: nil
            )
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldBeRequiredToFailBy otherGestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let view = gestureRecognizer.view, let other = otherGestureRecognizer.view else { return false }
            // A quick tap still edits normally once the block gesture fails.
            return other.isDescendant(of: view)
        }

        func stop() {
            displayLink?.invalidate()
            displayLink = nil
            originY = nil
            scrollView = nil
            activeGesture = nil
            hasMoved = false
        }

        @objc private func handleDrag(_ gesture: UIGestureRecognizer) {
            switch gesture.state {
            case .began:
                guard activeGesture == nil else { return }
                activeGesture = gesture
                let pickup = gesture.location(in: gesture.view).y
                originY = pickup
                scrollView = enclosingScrollView(of: gesture.view)
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                parent.onChanged(TimelineDrag(pickupY: pickup, translation: 0))
                let link = CADisplayLink(target: self, selector: #selector(scrollAtEdge(_:)))
                link.add(to: .main, forMode: .common)
                displayLink = link
            case .changed:
                guard activeGesture === gesture, let originY else { return }
                let translation = gesture.location(in: gesture.view).y - originY
                hasMoved = hasMoved || abs(translation) >= 4
                if hasMoved { parent.onChanged(TimelineDrag(pickupY: originY, translation: translation)) }
            case .ended:
                guard activeGesture === gesture, let originY else { return }
                let translation = hasMoved ? gesture.location(in: gesture.view).y - originY : 0
                let isInside = scrollView.map { $0.bounds.contains(gesture.location(in: $0)) } ?? true
                stop()
                if isInside {
                    parent.onEnded(TimelineDrag(pickupY: originY, translation: translation))
                } else {
                    parent.onCancelled()
                }
            case .cancelled, .failed:
                if activeGesture === gesture { cancel() }
            default:
                break
            }
        }

        @objc private func cancel() {
            guard let gesture = activeGesture else { return }
            stop()
            parent.onCancelled()
            gesture.isEnabled = false
            gesture.isEnabled = true
        }

        @objc private func scrollAtEdge(_ link: CADisplayLink) {
            guard hasMoved, let gesture = activeGesture, let view = gesture.view, let originY,
                  let scrollView, view.window != nil else { return }
            let fingerY = gesture.location(in: scrollView).y - scrollView.bounds.minY
            let edge: CGFloat = 64
            let speed: CGFloat
            if fingerY < edge {
                speed = -260 * min(1, max(0, (edge - fingerY) / edge))
            } else {
                speed = 260 * min(1, max(0, (fingerY - scrollView.bounds.height + edge) / edge))
            }
            guard speed != 0 else { return }

            let minimum = -scrollView.adjustedContentInset.top
            let canvasEnd = view.convert(CGPoint(x: 0, y: parent.canvasBottom), to: scrollView).y
            let maximum = max(minimum, min(scrollView.contentSize.height, canvasEnd)
                - scrollView.bounds.height + scrollView.adjustedContentInset.bottom)
            let step = CGFloat(min(link.targetTimestamp - link.timestamp, 0.05))
            let y = min(maximum, max(minimum, scrollView.contentOffset.y + speed * step))
            guard y != scrollView.contentOffset.y else { return }
            scrollView.setContentOffset(CGPoint(x: scrollView.contentOffset.x, y: y), animated: false)
            // The finger can be stationary while the canvas moves underneath it.
            let translation = gesture.location(in: view).y - originY
            parent.onChanged(TimelineDrag(pickupY: originY, translation: translation))
        }

        private func enclosingScrollView(of view: UIView?) -> UIScrollView? {
            var ancestor = view?.superview
            while let current = ancestor {
                if let scrollView = current as? UIScrollView { return scrollView }
                ancestor = current.superview
            }
            return nil
        }
    }
}
