import SwiftUI
import UIKit

/// The choices of "Affichage et accessibilité", kept in UserDefaults.
@Observable
@MainActor
final class AccessibilityOptions {
    private enum Key {
        static let simplifiedHome = "simplifiedHome"
        static let highContrast = "highContrast"
        static let showsListen = "showsListen"
        /// Also read outside this class.
        static let messagesStay = "messagesStay"
        static let haptics = "haptics"
        static let leftHanded = "leftHanded"
    }

    var simplifiedHome: Bool { didSet { save(simplifiedHome, Key.simplifiedHome) } }
    var highContrast: Bool {
        didSet {
            save(highContrast, Key.highContrast)
            applyContrast()
        }
    }
    var showsListen: Bool { didSet { save(showsListen, Key.showsListen) } }
    var messagesStay: Bool { didSet { save(messagesStay, Key.messagesStay) } }
    var haptics: Bool { didSet { save(haptics, Key.haptics) } }
    var leftHanded: Bool { didSet { save(leftHanded, Key.leftHanded) } }

    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        simplifiedHome = defaults.bool(forKey: Key.simplifiedHome)
        highContrast = defaults.bool(forKey: Key.highContrast)
        showsListen = defaults.object(forKey: Key.showsListen) as? Bool ?? true
        messagesStay = defaults.bool(forKey: Key.messagesStay)
        haptics = defaults.object(forKey: Key.haptics) as? Bool ?? true
        leftHanded = defaults.bool(forKey: Key.leftHanded)
    }

    /// For `noopFeedback`, which has no environment at hand when it fires.
    nonisolated static var hapticsEnabled: Bool {
        UserDefaults.standard.object(forKey: Key.haptics) as? Bool ?? true
    }

    /// Forces Increase Contrast on the windows, which sheets and covers inherit. Off follows the iPhone.
    func applyContrast() {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        for window in scenes.flatMap(\.windows) {
            if highContrast {
                window.traitOverrides.accessibilityContrast = .high
            } else {
                window.traitOverrides.remove(UITraitAccessibilityContrast.self)
            }
        }
    }

    private func save(_ value: Bool, _ key: String) {
        defaults.set(value, forKey: key)
    }
}

extension View {
    /// `sensoryFeedback`, silent when vibrations are off. All haptics go through here.
    func noopFeedback<T: Equatable>(
        _ feedback: SensoryFeedback,
        trigger: T,
        condition: @escaping (_ old: T, _ new: T) -> Bool = { _, _ in true }
    ) -> some View {
        sensoryFeedback(feedback, trigger: trigger) { old, new in
            AccessibilityOptions.hapticsEnabled && condition(old, new)
        }
    }
}
