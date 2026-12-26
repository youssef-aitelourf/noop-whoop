import NoopCore
import SwiftUI

/// Opens `TileEditorView`.
struct OrganizeButton: View {
    @State private var showEditor = false

    var body: some View {
        Button {
            showEditor = true
        } label: {
            Label("Organiser", systemImage: "square.grid.2x2")
        }
        .buttonStyle(.noopPill)
        .sheet(isPresented: $showEditor) {
            TileEditorView()
        }
    }
}

struct TileEditorView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

    private var hidden: [HomeCard] {
        HomeCard.allCases.filter { !appState.homeCards.contains($0) }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(appState.homeCards) { card in
                        TileEditorRow(card: card, isShown: true)
                    }
                    .onMove { appState.moveCard(from: $0, to: $1) }
                } header: {
                    header("Affichées")
                } footer: {
                    Text("Sur l'accueil, appuie longuement sur une carte pour la déplacer, changer sa taille ou la retirer.")
                        .foregroundStyle(NoopTheme.textSecondary)
                }
                .listRowBackground(NoopTheme.card)
                .listRowSeparatorTint(NoopTheme.separator)

                if !hidden.isEmpty {
                    Section {
                        ForEach(hidden) { card in
                            TileEditorRow(card: card, isShown: false)
                        }
                    } header: {
                        header("Masquées")
                    }
                    .listRowBackground(NoopTheme.card)
                    .listRowSeparatorTint(NoopTheme.separator)
                }
            }
            // Always in edit mode, for the drag handles.
            .environment(\.editMode, .constant(.active))
            .noopFeedback(.selection, trigger: appState.homeCards)
            .scrollContentBackground(.hidden)
            .background(NoopTheme.background)
            .navigationTitle("Organiser")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Menu("Plus d'actions", systemImage: "ellipsis") {
                        Button("Tout afficher", systemImage: "plus.square.on.square") { appState.showAllCards() }
                            .disabled(hidden.isEmpty)
                        Button("Tout retirer", systemImage: "minus.square") { appState.removeAllCards() }
                            .disabled(appState.homeCards.isEmpty)
                        Button("Remettre l'accueil d'origine", systemImage: "arrow.counterclockwise") {
                            appState.resetCards()
                        }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Terminé") { dismiss() }
                }
            }
        }
    }

    private func header(_ title: LocalizedStringKey) -> some View {
        Text(title)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(NoopTheme.textSecondary)
            .textCase(nil)
    }
}

private struct TileEditorRow: View {
    let card: HomeCard
    let isShown: Bool

    @Environment(AppState.self) private var appState
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// Above the default text size, the title and the buttons no longer share a row.
    private var isStacked: Bool { dynamicTypeSize > .large }

    var body: some View {
        let layout = isStacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: NoopTheme.Space.xs))
            : AnyLayout(HStackLayout(spacing: NoopTheme.Space.xs))
        layout {
            HStack(spacing: isStacked ? NoopTheme.Space.s : NoopTheme.Space.xs) {
                CardIcon(symbol: card.symbol, tint: card.tint)
                Text(verbatim: card.title)
                    .foregroundStyle(NoopTheme.textPrimary)
                    // Four buttons leave little room: a single word shrinks rather than breaks.
                    .lineLimit(isStacked ? nil : card.title.contains(where: \.isWhitespace) ? 2 : 1)
                    .minimumScaleFactor(isStacked ? 1 : 0.7)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: isStacked ? NoopTheme.Space.xs : 2) {
                if isShown {
                    button("chevron.up", "Monter \(card.title)", disabled: card == appState.homeCards.first) {
                        appState.moveCard(card, by: -1)
                    }
                    button("chevron.down", "Descendre \(card.title)", disabled: card == appState.homeCards.last) {
                        appState.moveCard(card, by: 1)
                    }
                    sizeButton
                    button("minus", "Retirer \(card.title)") { appState.setCard(card, visible: false) }
                } else {
                    button("plus", "Ajouter : \(card.title)") { appState.setCard(card, visible: true) }
                }
            }
        }
    }

    private var sizeButton: some View {
        let isLarge = card.size(resized: appState.resizedCards) == .large
        return button(
            isLarge ? "rectangle.split.2x1" : "rectangle",
            isLarge ? "Petite taille : \(card.title)" : "Grande taille : \(card.title)"
        ) {
            appState.resizeCard(card)
        }
    }

    @ViewBuilder
    private func button(
        _ symbol: String, _ label: LocalizedStringKey, disabled: Bool = false, action: @escaping () -> Void
    ) -> some View {
        let button = Button(action: action) {
            Image(systemName: symbol)
        }
        .disabled(disabled)
        .accessibilityLabel(label)
        if isStacked {
            button.buttonStyle(.noopIcon)
        } else {
            button.buttonStyle(CompactIconStyle())
        }
    }
}

/// The round button, a little narrower, so that four of them and the title fit on one row.
private struct CompactIconStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(isEnabled ? NoopTheme.textPrimary : NoopTheme.textMuted.opacity(0.5))
            .frame(width: 38, height: 38)
            .background(NoopTheme.track, in: Circle())
            .noopContrastOutline(Circle())
            .frame(width: 40, height: 44)
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}
