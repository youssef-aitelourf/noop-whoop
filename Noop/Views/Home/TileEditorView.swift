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

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: NoopTheme.Space.xs))
            : AnyLayout(HStackLayout(spacing: NoopTheme.Space.xs))
        layout {
            HStack(spacing: NoopTheme.Space.s) {
                CardIcon(symbol: card.symbol, tint: card.tint)
                Text(verbatim: card.title)
                    .foregroundStyle(NoopTheme.textPrimary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: NoopTheme.Space.xs) {
                if isShown {
                    button("chevron.up", "Monter \(card.title)", disabled: card == appState.homeCards.first) {
                        appState.moveCard(card, by: -1)
                    }
                    button("chevron.down", "Descendre \(card.title)", disabled: card == appState.homeCards.last) {
                        appState.moveCard(card, by: 1)
                    }
                    button("minus", "Retirer \(card.title)") { appState.setCard(card, visible: false) }
                } else {
                    button("plus", "Ajouter : \(card.title)") { appState.setCard(card, visible: true) }
                }
            }
        }
    }

    private func button(
        _ symbol: String, _ label: LocalizedStringKey, disabled: Bool = false, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
        }
        .buttonStyle(.noopIcon)
        .disabled(disabled)
        .accessibilityLabel(label)
    }
}
