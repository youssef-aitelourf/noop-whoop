import NoopCore
import SwiftUI

extension View {
    /// A long press on a home card moves it, resizes it or removes it, without opening the editor.
    func homeCardMenu(_ card: HomeCard, canResize: Bool = true) -> some View {
        modifier(HomeCardMenu(cards: [card], canResize: canResize && card.canResize))
    }

    /// The strap tile stands for two cards: they go together.
    func homeStrapMenu() -> some View {
        modifier(HomeCardMenu(cards: [.recovery, .strain], canResize: false))
    }
}

private struct HomeCardMenu: ViewModifier {
    let cards: [HomeCard]
    let canResize: Bool

    @Environment(AppState.self) private var appState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .contentShape(
                .contextMenuPreview, RoundedRectangle(cornerRadius: NoopTheme.Radius.card, style: .continuous)
            )
            .contextMenu {
                if let card = cards.first, cards.count == 1 {
                    Button("Monter", systemImage: "chevron.up") {
                        change { appState.moveCard(card, by: -1) }
                    }
                    .disabled(card == appState.homeCards.first)
                    Button("Descendre", systemImage: "chevron.down") {
                        change { appState.moveCard(card, by: 1) }
                    }
                    .disabled(card == appState.homeCards.last)
                    if canResize {
                        let isFull = card.isFullWidth(resized: appState.resizedCards)
                        Button(
                            isFull ? "Demi-largeur" : "Pleine largeur",
                            systemImage: isFull ? "rectangle.split.2x1" : "rectangle"
                        ) {
                            change { appState.resizeCard(card) }
                        }
                    }
                }
                Button("Retirer de l'accueil", systemImage: "minus.circle") {
                    change { cards.forEach { appState.setCard($0, visible: false) } }
                }
            }
    }

    private func change(_ action: () -> Void) {
        withAnimation(reduceMotion ? nil : .snappy, action)
    }
}
