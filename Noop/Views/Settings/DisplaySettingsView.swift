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

            section("Lecture") {
                option(
                    "Accueil simplifié", "Un seul score à la fois, en grand.",
                    isOn: $options.simplifiedHome
                )
                Hairline()
                option(
                    "Contraste élevé", "Suit l'iPhone. Tu peux le forcer ici.",
                    isOn: $options.highContrast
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
                option("Boutons du côté gauche", "Les « + » passent à gauche.", isOn: $options.leftHanded)
                Hairline()
                systemSettings
            }
        }
        .noopFeedback(.selection, trigger: choices)
    }

    private var choices: [Bool] {
        [
            options.simplifiedHome, options.highContrast, options.showsListen,
            options.messagesStay, options.haptics, options.leftHanded,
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
            Text("Ouvre la page de Noop dans Réglages. Reviens ensuite en arrière, puis ouvre Accessibilité.")
                .font(.footnote)
                .foregroundStyle(NoopTheme.textSecondary)
        }
    }
}
