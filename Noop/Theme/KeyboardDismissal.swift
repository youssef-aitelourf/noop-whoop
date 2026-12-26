import SwiftUI
import UIKit

extension View {
    /// Every screen with a text field: "OK" above the keyboard, and scrolling down closes it.
    /// Once per screen, on its scroll view: a second one would show a second "OK".
    /// Without `showsDone`, the field carries its own `KeyboardCloseButton`.
    func noopKeyboard(showsDone: Bool = true) -> some View {
        scrollDismissesKeyboard(.interactively)
            .toolbar {
                if showsDone {
                    ToolbarItemGroup(placement: .keyboard) {
                        Spacer()
                        Button("OK") { KeyboardDismissal.close() }
                    }
                }
            }
    }
}

/// Inside a field that sits above the keyboard, where "OK" would cover it.
struct KeyboardCloseButton: View {
    var body: some View {
        Button {
            KeyboardDismissal.close()
        } label: {
            Image(systemName: "keyboard.chevron.compact.down")
                .font(.body)
                .foregroundStyle(NoopTheme.textSecondary)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.pressable)
        .accessibilityLabel("Fermer le clavier")
        .accessibilityShowsLargeContentViewer {
            Label("Fermer le clavier", systemImage: "keyboard.chevron.compact.down")
        }
    }
}

/// A tap outside the field closes the keyboard, on every screen and sheet.
/// On the window: a SwiftUI tap gesture on a page would compete with its pickers and buttons.
@MainActor
final class KeyboardDismissal: NSObject, UIGestureRecognizerDelegate {
    static let shared = KeyboardDismissal()

    static func close() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }

    func install() {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        for window in scenes.flatMap(\.windows)
        where window.gestureRecognizers?.contains(where: { $0.delegate === self }) != true {
            let tap = UITapGestureRecognizer(target: self, action: #selector(tapped))
            // What is tapped still gets the tap.
            tap.cancelsTouchesInView = false
            tap.delegate = self
            window.addGestureRecognizer(tap)
        }
    }

    @objc private func tapped() { Self.close() }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard let window = gestureRecognizer.view, let field = Self.focusedField(in: window) else { return false }
        // Going to another field keeps the keyboard open.
        var view = touch.view
        while let current = view {
            if current is UITextField || current is UITextView { return false }
            view = current.superview
        }
        // So does the row of the field: its padding, its unit, its clear and send buttons.
        let row = field.convert(field.bounds, to: window).insetBy(dx: 0, dy: -12)
        let y = touch.location(in: window).y
        return y < row.minY || y > row.maxY
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
    ) -> Bool { true }

    private static func focusedField(in view: UIView) -> UIView? {
        if view.isFirstResponder { return view is UITextField || view is UITextView ? view : nil }
        for subview in view.subviews {
            if let field = focusedField(in: subview) { return field }
        }
        return nil
    }
}
