import SwiftUI
import UIKit

/// How the app looks. High contrast follows the light or dark setting of the iPhone.
enum Appearance: String, CaseIterable, Identifiable {
    case system, light, dark, highContrast

    var id: Self { self }
}

/// How the figures of the cards are drawn.
enum FigureStyle: String, CaseIterable, Identifiable {
    case wide, regular, light

    var id: Self { self }

    var weight: Font.Weight {
        switch self {
        case .wide: .bold
        case .regular: .semibold
        case .light: .regular
        }
    }

    var width: Font.Width { self == .wide ? .expanded : .standard }

    /// Share of the point size, so that it follows the text size.
    var tracking: Double {
        switch self {
        case .wide: 0
        case .regular: -0.01
        case .light: -0.02
        }
    }

    /// Weight of the card title and of the unit.
    var labelWeight: Font.Weight {
        switch self {
        case .wide: .semibold
        case .regular: .medium
        case .light: .regular
        }
    }
}

/// The choices of "Affichage et accessibilité", kept in UserDefaults.
@Observable
@MainActor
final class AccessibilityOptions {
    private enum Key {
        static let simplifiedHome = "simplifiedHome"
        static let appearance = "appearance"
        /// The switch of 0.1.28, read once.
        static let highContrast = "highContrast"
        static let figureStyle = "figureStyle"
        static let showsListen = "showsListen"
        /// Also read outside this class.
        static let messagesStay = "messagesStay"
        static let haptics = "haptics"
        static let leftHanded = "leftHanded"
    }

    var simplifiedHome: Bool { didSet { save(simplifiedHome, Key.simplifiedHome) } }
    var appearance: Appearance {
        didSet {
            defaults.set(appearance.rawValue, forKey: Key.appearance)
            applyAppearance()
        }
    }
    var figureStyle: FigureStyle { didSet { defaults.set(figureStyle.rawValue, forKey: Key.figureStyle) } }
    var showsListen: Bool { didSet { save(showsListen, Key.showsListen) } }
    var messagesStay: Bool { didSet { save(messagesStay, Key.messagesStay) } }
    var haptics: Bool { didSet { save(haptics, Key.haptics) } }
    var leftHanded: Bool { didSet { save(leftHanded, Key.leftHanded) } }

    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        simplifiedHome = defaults.bool(forKey: Key.simplifiedHome)
        appearance = defaults.string(forKey: Key.appearance).flatMap(Appearance.init)
            ?? (defaults.bool(forKey: Key.highContrast) ? .highContrast : .system)
        figureStyle = defaults.string(forKey: Key.figureStyle).flatMap(FigureStyle.init) ?? .regular
        showsListen = defaults.object(forKey: Key.showsListen) as? Bool ?? true
        messagesStay = defaults.bool(forKey: Key.messagesStay)
        haptics = defaults.object(forKey: Key.haptics) as? Bool ?? true
        leftHanded = defaults.bool(forKey: Key.leftHanded)
    }

    /// For `noopFeedback`, which has no environment at hand when it fires.
    nonisolated static var hapticsEnabled: Bool {
        UserDefaults.standard.object(forKey: Key.haptics) as? Bool ?? true
    }

    /// Set on the windows, which sheets and covers inherit. Increase Contrast of the iPhone always counts.
    func applyAppearance() {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        for window in scenes.flatMap(\.windows) {
            window.overrideUserInterfaceStyle = switch appearance {
            case .light: .light
            case .dark: .dark
            case .system, .highContrast: .unspecified
            }
            if appearance == .highContrast {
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
