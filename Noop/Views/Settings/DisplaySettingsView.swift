import SwiftUI
import UIKit

struct DisplaySettingsView: View {
    @Environment(AccessibilityOptions.self) private var options
    @Environment(\.openURL) private var openURL
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        @Bindable var options = options

        SettingsPage("Affichage et accessibilité") {
            preview
            appearance
            figures

            section("Lecture") {
                option(
                    "Accueil simplifié", "Un seul score à la fois, en grand.",
                    isOn: $options.simplifiedHome
                )
                Hairline()
                option(
                    "Bouton « Écouter »", "Lit les résumés à voix haute.",
                    isOn: $options.showsListen
                )
            }

            section("Gestes et temps") {
                option(
                    "Messages sans limite de temps", "« Annuler » reste jusqu'à ton appui.",
                    isOn: $options.messagesStay
                )
                Hairline()
                option("Vibrations", "Confirment ce que tu fais.", isOn: $options.haptics)
                Hairline()
                option("Boutons du côté gauche", "Le « + » de chaque repas passe à gauche.", isOn: $options.leftHanded)
                Hairline()
                systemSettings
            }
        }
        .noopFeedback(.selection, trigger: choices)
        .noopFeedback(.selection, trigger: options.appearance)
        .noopFeedback(.selection, trigger: options.figureStyle)
    }

    private var choices: [Bool] {
        [
            options.simplifiedHome, options.showsListen, options.messagesStay,
            options.haptics, options.leftHanded,
        ]
    }

    // MARK: - Preview

    private var preview: some View {
        VStack(alignment: .leading, spacing: NoopTheme.Space.s) {
            ViewThatFits(in: .horizontal) {
                HStack {
                    previewTitle
                    Spacer(minLength: NoopTheme.Space.s)
                    StateMark(.recovery(.green))
                }
                VStack(alignment: .leading, spacing: NoopTheme.Space.xxs) {
                    previewTitle
                    StateMark(.recovery(.green))
                }
            }
            .font(.body.weight(.semibold))

            let layout = options.simplifiedHome || typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: NoopTheme.Space.s))
                : AnyLayout(HStackLayout(spacing: NoopTheme.Space.m))
            layout {
                HeroFigure(text: "78", unit: "%", size: options.simplifiedHome ? .hero : .tile)
                NotchBar(fraction: 0.78, color: NoopTheme.recoveryGreen, mark: 0.65)
            }

            HStack(spacing: NoopTheme.Space.s) {
                if options.leftHanded { previewAdd }
                if options.leftHanded { Spacer(minLength: 0) }
                ListenButton { String(localized: "Exemple : récupération 78 %, haute.") }
                if !options.leftHanded {
                    Spacer(minLength: 0)
                    previewAdd
                }
            }
        }
        .noopCard(padding: NoopTheme.Space.screen)
    }

    private var previewTitle: some View {
        Text("Aperçu")
            .foregroundStyle(NoopTheme.textSecondary)
    }

    /// Shows the side only: nothing to add here.
    private var previewAdd: some View {
        Image(systemName: "plus")
            .font(.body.weight(.semibold))
            .foregroundStyle(NoopTheme.textPrimary)
            .frame(width: 44, height: 44)
            .background(NoopTheme.track, in: Circle())
            .noopContrastOutline(Circle())
            .accessibilityHidden(true)
    }

    // MARK: - Appearance

    private var appearance: some View {
        VStack(alignment: .leading, spacing: NoopTheme.Space.s) {
            Text("Apparence")
                .font(.title3.weight(.semibold))
                .foregroundStyle(NoopTheme.textPrimary)
                .accessibilityAddTraits(.isHeader)
            let columns = Array(
                repeating: GridItem(.flexible(), spacing: NoopTheme.Space.s),
                count: typeSize.isAccessibilitySize ? 1 : 2
            )
            LazyVGrid(columns: columns, spacing: NoopTheme.Space.s) {
                ForEach(Appearance.allCases) { choice(of: $0) }
            }
            Text("Contraste élevé suit le mode clair ou sombre de l'iPhone.")
                .font(.footnote)
                .foregroundStyle(NoopTheme.textSecondary)
        }
        .padding(.top, NoopTheme.Space.xs)
    }

    private func choice(of appearance: Appearance) -> some View {
        let isSelected = options.appearance == appearance
        let shape = RoundedRectangle(cornerRadius: NoopTheme.Radius.inner, style: .continuous)
        return Button {
            options.appearance = appearance
        } label: {
            HStack(spacing: NoopTheme.Space.xs) {
                Image(systemName: appearance.symbol)
                    .accessibilityHidden(true)
                Text(verbatim: appearance.title)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(isSelected ? NoopTheme.onAccent : NoopTheme.textPrimary)
            .padding(.horizontal, NoopTheme.Space.m)
            .frame(maxWidth: .infinity, minHeight: 56)
            .background(isSelected ? NoopTheme.accent : NoopTheme.card, in: shape)
            .noopContrastOutline(shape)
        }
        .buttonStyle(.pressable)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    // MARK: - Figures

    private var figures: some View {
        VStack(alignment: .leading, spacing: NoopTheme.Space.s) {
            Text("Chiffres")
                .font(.title3.weight(.semibold))
                .foregroundStyle(NoopTheme.textPrimary)
                .accessibilityAddTraits(.isHeader)
            let columns = Array(
                repeating: GridItem(.flexible(), spacing: NoopTheme.Space.s),
                count: typeSize.isAccessibilitySize ? 1 : FigureStyle.allCases.count
            )
            LazyVGrid(columns: columns, spacing: NoopTheme.Space.s) {
                ForEach(FigureStyle.allCases) { choice(of: $0) }
            }
        }
        .padding(.top, NoopTheme.Space.xs)
    }

    private func choice(of style: FigureStyle) -> some View {
        let isSelected = options.figureStyle == style
        let shape = RoundedRectangle(cornerRadius: NoopTheme.Radius.inner, style: .continuous)
        return Button {
            options.figureStyle = style
        } label: {
            VStack(spacing: NoopTheme.Space.xxs) {
                HeroFigure(text: 2781.0.appFormatted(decimals: 0), size: .tile, style: style)
                Text(verbatim: style.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(isSelected ? NoopTheme.textPrimary : NoopTheme.textSecondary)
            }
            // Narrow sides: three figures share the width.
            .padding(.horizontal, NoopTheme.Space.xs)
            .padding(.vertical, NoopTheme.Space.s)
            .frame(maxWidth: .infinity, minHeight: 56)
            .background(NoopTheme.card, in: shape)
            .noopContrastOutline(shape)
            // The sample keeps its own color, so the choice is shown by an outline, over the one of high contrast.
            .overlay { if isSelected { shape.strokeBorder(NoopTheme.accent, lineWidth: NoopTheme.outlineWidth) } }
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(style.title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    // MARK: - Options

    private func section(_ title: LocalizedStringKey, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: NoopTheme.Space.xs) {
            Text(title)
                .font(.title3.weight(.semibold))
                .foregroundStyle(NoopTheme.textPrimary)
                .accessibilityAddTraits(.isHeader)
            VStack(spacing: 0) {
                Hairline()
                content()
            }
        }
        .padding(.top, NoopTheme.Space.xs)
    }

    private func option(_ title: LocalizedStringKey, _ detail: LocalizedStringKey, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            VStack(alignment: .leading, spacing: NoopTheme.Space.xxs) {
                Text(title)
                    .foregroundStyle(NoopTheme.textPrimary)
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(NoopTheme.textSecondary)
            }
            .multilineTextAlignment(.leading)
        }
        .padding(.vertical, NoopTheme.Space.s)
    }

    private var systemSettings: some View {
        VStack(alignment: .leading, spacing: NoopTheme.Space.xxs) {
            Button {
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            } label: {
                SettingsRow(title: "Taille du texte, gras, animations", value: "iPhone")
            }
            .buttonStyle(.pressable)
            Text("Ouvre la page de Vigie dans Réglages. Reviens ensuite en arrière, puis ouvre Accessibilité.")
                .font(.footnote)
                .foregroundStyle(NoopTheme.textSecondary)
        }
    }
}

extension FigureStyle {
    var title: String {
        switch self {
        case .wide: String(localized: "Large")
        case .regular: String(localized: "Normale")
        case .light: String(localized: "Fine")
        }
    }
}

extension Appearance {
    var title: String {
        switch self {
        case .system: String(localized: "Système")
        case .light: String(localized: "Clair")
        case .dark: String(localized: "Sombre")
        case .highContrast: String(localized: "Contraste élevé")
        }
    }

    fileprivate var symbol: String {
        switch self {
        case .system: "iphone"
        case .light: "sun.max"
        case .dark: "moon"
        case .highContrast: "circle.lefthalf.filled"
        }
    }
}
