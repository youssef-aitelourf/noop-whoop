import NoopCore
import SwiftUI
import UIKit

/// The bar of the four pages, with the + sunk in the middle. Everything is laid out from the center, so that both
/// sides mirror each other.
struct NoopTabBar: View {
    @Binding var showsAdd: Bool

    @Environment(AppState.self) private var appState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let height: CGFloat = 64
    static let buttonSide: CGFloat = 58
    /// Between the button and the bar.
    static let gap: CGFloat = 7
    static let sideMargin: CGFloat = 16
    /// How far the bar sinks into the margin of the home indicator.
    static let sink: CGFloat = 12
    /// What the pages leave free above the bar, so that their last line ends above the button.
    static let overhang: CGFloat = buttonSide / 2 + gap

    var body: some View {
        let shape = NotchedBar(notchRadius: Self.buttonSide / 2 + Self.gap)
        ZStack(alignment: .top) {
            HStack(spacing: 0) {
                side([.home, .activity])
                Color.clear.frame(width: Self.buttonSide + 2 * Self.gap)
                side([.sleep, .nutrition])
            }
            .padding(.horizontal, NoopTheme.Space.xs)
            .frame(height: Self.height)
            .background(NoopTheme.cardElevated, in: shape)
            .overlay { shape.stroke(NoopTheme.separator, lineWidth: 1) }
            .noopContrastOutline(shape)
            addButton
                .offset(y: -Self.buttonSide / 2)
        }
        .frame(maxWidth: 520)
        .padding(.horizontal, Self.sideMargin)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Barre d'onglets")
        .accessibilityAddTraits(.isTabBar)
        .noopFeedback(.selection, trigger: appState.selectedTab)
    }

    private func side(_ tabs: [NoopTab]) -> some View {
        HStack(spacing: 0) {
            ForEach(tabs, id: \.self) { tab in
                item(tab)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func item(_ tab: NoopTab) -> some View {
        let isSelected = appState.selectedTab == tab
        return Button {
            if showsAdd { close() }
            if isSelected {
                TabReturn.toStart()
            } else {
                appState.selectedTab = tab
            }
        } label: {
            VStack(spacing: 3) {
                Image(systemName: tab.symbol)
                    .font(.system(size: 20, weight: .medium))
                    .frame(height: 24)
                Text(tab.title)
                    .font(.system(size: 11, weight: isSelected ? .bold : .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .foregroundStyle(isSelected ? NoopTheme.textPrimary : NoopTheme.textSecondary)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(tab.title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        // The bar keeps its size: a long press shows the tab in large, as the one of iOS does.
        .accessibilityShowsLargeContentViewer { Label(tab.title, systemImage: tab.symbol) }
    }

    private var addButton: some View {
        Button {
            withAnimation(reduceMotion ? nil : .snappy) { showsAdd.toggle() }
        } label: {
            // Drawn rather than a symbol, which sits half a pixel off the center. Even sizes: whole pixels on every screen.
            ZStack {
                Capsule().frame(width: 22, height: 4)
                Capsule().frame(width: 4, height: 22)
            }
            .foregroundStyle(NoopTheme.onAccent)
            .rotationEffect(.degrees(showsAdd ? 45 : 0))
            .frame(width: Self.buttonSide, height: Self.buttonSide)
            .background(NoopTheme.accent, in: Circle())
            .contentShape(Circle())
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(showsAdd ? "Fermer le menu d'ajout" : "Ajouter")
        .accessibilityShowsLargeContentViewer { Label("Ajouter", systemImage: "plus") }
    }

    private func close() {
        withAnimation(reduceMotion ? nil : .snappy) { showsAdd = false }
    }
}

extension NoopTab {
    var title: LocalizedStringKey {
        switch self {
        case .home: "Accueil"
        case .activity: "Activité"
        case .sleep: "Sommeil"
        case .nutrition: "Nutrition"
        }
    }

    var symbol: String {
        switch self {
        case .home: "house.fill"
        case .activity: "figure.run"
        case .sleep: "bed.double.fill"
        case .nutrition: "fork.knife"
        }
    }
}

/// A capsule with a half circle taken out of the middle of its top, its two corners softened.
struct NotchedBar: Shape {
    let notchRadius: CGFloat
    var corner: CGFloat = 6

    /// The left half is drawn, the right one is its mirror image: they cannot differ.
    func path(in rect: CGRect) -> Path {
        let radius = rect.height / 2
        let top = rect.minY
        let middle = rect.midX
        // Where a corner circle under the top edge touches the notch from outside.
        let reach = notchRadius + corner
        let across = (reach * reach - corner * corner).squareRoot()
        let angle = Double(asin(corner / reach)) * 180 / .pi

        var left: [CGPoint] = []
        // From the bottom of the notch up to its corner, over the corner, then around the end of the bar.
        arc(&left, center: CGPoint(x: middle, y: top), radius: notchRadius, from: 90, to: 180 - angle)
        arc(&left, center: CGPoint(x: middle - across, y: top + corner), radius: corner, from: -angle, to: -90)
        arc(&left, center: CGPoint(x: rect.minX + radius, y: rect.midY), radius: radius, from: 270, to: 90)
        let right = left.reversed().map { CGPoint(x: 2 * middle - $0.x, y: $0.y) }

        var path = Path()
        path.addLines(left + right)
        path.closeSubpath()
        return path
    }

    /// In steps of one degree, too small to be seen. Angles go down the screen.
    private func arc(_ points: inout [CGPoint], center: CGPoint, radius: CGFloat, from: Double, to: Double) {
        let steps = max(1, Int(abs(to - from).rounded(.up)))
        for step in 0...steps {
            let angle = (from + (to - from) * Double(step) / Double(steps)) * .pi / 180
            points.append(CGPoint(x: center.x + radius * cos(angle), y: center.y + radius * sin(angle)))
        }
    }
}

/// Touching the open tab again: back to its first page, else to its top, as the bar of iOS does.
@MainActor
private enum TabReturn {
    static func toStart() {
        let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
        guard let root = windows.first(where: \.isKeyWindow)?.rootViewController,
              let tabs = first(UITabBarController.self, in: root),
              let page = tabs.selectedViewController
        else { return }
        if let stack = first(UINavigationController.self, in: page), stack.viewControllers.count > 1 {
            stack.popToRootViewController(animated: true)
        } else if let scroll = scrollView(in: page.view) {
            scroll.setContentOffset(CGPoint(x: scroll.contentOffset.x, y: -scroll.adjustedContentInset.top), animated: true)
        }
    }

    private static func first<Controller: UIViewController>(_ type: Controller.Type, in parent: UIViewController) -> Controller? {
        if let found = parent as? Controller { return found }
        for child in parent.children {
            if let found = first(type, in: child) { return found }
        }
        return nil
    }

    /// The one of the page itself: tall, and not a row that scrolls sideways.
    private static func scrollView(in view: UIView) -> UIScrollView? {
        if let scroll = view as? UIScrollView, scroll.bounds.height > 300 { return scroll }
        for child in view.subviews where !child.isHidden {
            if let found = scrollView(in: child) { return found }
        }
        return nil
    }
}
