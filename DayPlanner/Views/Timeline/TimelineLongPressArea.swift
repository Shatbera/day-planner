import SwiftUI
import UIKit

/// A native long press supplies the touch location without installing a drag gesture on the scroll view.
struct TimelineLongPressArea: UIViewRepresentable {
    var onChanged: (CGPoint?) -> Void
    var onEnded: (CGPoint) -> Void

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .clear
        let gesture = UILongPressGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.handlePress(_:))
        )
        gesture.minimumPressDuration = 0.45
        gesture.allowableMovement = 10
        view.addGestureRecognizer(gesture)
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        context.coordinator.parent = self
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    @MainActor
    final class Coordinator: NSObject {
        var parent: TimelineLongPressArea

        init(parent: TimelineLongPressArea) {
            self.parent = parent
        }

        @objc func handlePress(_ gesture: UILongPressGestureRecognizer) {
            switch gesture.state {
            case .began, .changed:
                parent.onChanged(gesture.location(in: gesture.view))
            case .ended:
                parent.onEnded(gesture.location(in: gesture.view))
                parent.onChanged(nil)
            case .cancelled, .failed:
                parent.onChanged(nil)
            default:
                break
            }
        }
    }
}
