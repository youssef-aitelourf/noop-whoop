import SwiftUI
import UIKit

/// Leaves room for our bar under a tab and under every page opened from it.
///
/// `safeAreaInset` around a `NavigationStack` does not reach its pages: they read the safe area of UIKit.
/// This one is set there, on the controller of the tab.
struct BarRoom: UIViewControllerRepresentable {
    let height: CGFloat

    func makeUIViewController(context: Context) -> Controller { Controller() }

    func updateUIViewController(_ controller: Controller, context: Context) {
        controller.height = height
    }

    final class Controller: UIViewController {
        var height: CGFloat = 0 {
            didSet { if height != oldValue { apply() } }
        }

        override func loadView() {
            view = UIView()
            view.isUserInteractionEnabled = false
            view.backgroundColor = .clear
        }

        override func didMove(toParent parent: UIViewController?) {
            super.didMove(toParent: parent)
            apply()
        }

        private func apply() {
            guard let parent, parent.additionalSafeAreaInsets.bottom != height else { return }
            parent.additionalSafeAreaInsets.bottom = height
        }
    }
}
