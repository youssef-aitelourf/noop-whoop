import NoopCore
import SwiftUI

/// What the + of the bar offers, just above it: food, a session, the coach.
struct AddMenuPanel: View {
    enum Choice {
        case food(AddFoodMenu.Choice)
        case session
        case liveWorkout(LiveWorkoutSport)
        case resumeLiveWorkout
        case coach
    }

    /// The day on screen when it is not today: what is added goes there.
    let pastDay: String?
    let activeSport: LiveWorkoutSport?
    let choose: (Choice) -> Void
    let close: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize

    private var isStacked: Bool { typeSize.isAccessibilitySize }

    var body: some View {
        // Scrolls only when the largest texts do not fit.
        ViewThatFits(in: .vertical) {
            tiles
            ScrollView { tiles }
        }
        .background(NoopTheme.card, in: shape)
        .overlay { shape.strokeBorder(NoopTheme.separator, lineWidth: 1) }
        .noopContrastOutline(shape)
        .clipShape(shape)
        .accessibilityElement(children: .contain)
        // Not modal: the button that closes it is outside.
        .accessibilityAction(.escape, close)
        .onAppear { AccessibilityNotification.ScreenChanged().post() }
    }

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: NoopTheme.Radius.card, style: .continuous)
    }

    private var tiles: some View {
        VStack(spacing: NoopTheme.Space.xs) {
            if let pastDay {
                Text("Ajouté au \(pastDay)")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(NoopTheme.textSecondary)
                    .multilineTextAlignment(.center)
                    .padding(.vertical, NoopTheme.Space.xxs)
            }
            row {
                ForEach(AddFoodMenu.Choice.allCases) { choice in
                    tile(choice.title, tint: NoopTheme.Tints.breakfast, action: .food(choice)) {
                        Image(systemName: choice.symbol).font(.title2)
                    }
                }
            }
            if let activeSport {
                row {
                    tile(
                        "Reprendre \(activeSport.shortFrenchName)",
                        spoken: "Revenir à l'activité en cours",
                        tint: NoopTheme.Tints.recoveryHigh,
                        action: .resumeLiveWorkout
                    ) {
                        Image(systemName: activeSport.symbol).font(.title2)
                    }
                }
            } else {
                row {
                    ForEach(LiveWorkoutSport.allCases) { sport in
                        tile(
                            LocalizedStringKey(sport.shortFrenchName),
                            spoken: LocalizedStringKey("Démarrer \(sport.frenchName) en direct"),
                            tint: NoopTheme.Tints.activity,
                            action: .liveWorkout(sport)
                        ) {
                            Image(systemName: sport.symbol).font(.title2)
                        }
                    }
                }
            }
            row {
                tile("Séance", spoken: "Ajouter une séance passée", tint: NoopTheme.Tints.activity, action: .session) {
                    Image(systemName: "calendar.badge.plus").font(.title2)
                }
                tile("Coach", spoken: "Ouvrir le coach", tint: NoopTheme.Tints.recoveryHigh, action: .coach) {
                    CoachLogo().frame(width: 26, height: 26)
                }
            }
        }
        .padding(NoopTheme.Space.s)
    }

    private func row<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        let layout = isStacked
            ? AnyLayout(VStackLayout(spacing: NoopTheme.Space.xs))
            : AnyLayout(HStackLayout(spacing: NoopTheme.Space.xs))
        return layout { content() }
            // As tall as the tallest of the row.
            .fixedSize(horizontal: false, vertical: true)
    }

    private func tile<Icon: View>(
        _ title: LocalizedStringKey, spoken: LocalizedStringKey? = nil, tint: Tint, action: Choice,
        @ViewBuilder icon: () -> Icon
    ) -> some View {
        let shape = RoundedRectangle(cornerRadius: NoopTheme.Radius.inner, style: .continuous)
        let layout = isStacked
            ? AnyLayout(HStackLayout(spacing: NoopTheme.Space.m))
            : AnyLayout(VStackLayout(spacing: NoopTheme.Space.xs))
        return Button {
            choose(action)
        } label: {
            layout {
                icon()
                    .frame(height: 28)
                    .accessibilityHidden(true)
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(isStacked ? nil : 1)
                    .minimumScaleFactor(0.8)
                if isStacked { Spacer(minLength: 0) }
            }
            .foregroundStyle(tint.ink)
            .padding(NoopTheme.Space.s)
            .frame(maxWidth: .infinity, minHeight: isStacked ? 56 : 88, maxHeight: .infinity)
            .background(tint.fill, in: shape)
            .noopContrastOutline(shape)
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(spoken ?? title)
    }
}
