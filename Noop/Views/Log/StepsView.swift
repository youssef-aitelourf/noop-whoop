import NoopCore
import SwiftUI

struct StepsView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.scenePhase) private var scenePhase
    @State private var access = StepAccess.current
    @State private var isLoading = false
    @State private var loadFailed = false

    private var showsSteps: Bool { access == .authorized || !appState.stepsByDay.isEmpty }

    var body: some View {
        ScrollView {
            VStack(spacing: NoopTheme.Space.m) {
                if showsSteps {
                    StepsSummary()
                }
                accessCard
                calibrationCard
                Text("Priorité à l'iPhone quand il bouge ; le WHOOP 4.0 prend le relais quand le téléphone est posé.")
                    .font(.footnote)
                    .foregroundStyle(NoopTheme.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, NoopTheme.Space.screen)
            .padding(.vertical, NoopTheme.Space.m)
        }
        .refreshable {
            await appState.refreshAll(readsSteps: false)
            await load()
        }
        .background(NoopTheme.background.ignoresSafeArea())
        .navigationTitle(VitalsTile.steps.title)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            // Opening this page is the request: iOS asks for the permission the first time.
            if access == .authorized || access == .notAsked { await load() }
        }
        // Coming back from the permission alert or from iOS Settings.
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            access = .current
            if access == .authorized { Task { await load() } }
        }
    }

    @ViewBuilder
    private var accessCard: some View {
        switch access {
        case .unavailable: StepsUnavailableCard()
        case .notAsked: StepsActivationCard(isLoading: isLoading) { Task { await load() } }
        case .denied: StepsDeniedCard()
        case .authorized:
            if loadFailed {
                StepsFailureCard(isLoading: isLoading) { Task { await load() } }
            }
        }
    }

    private var calibrationCard: some View {
        let shape = RoundedRectangle(cornerRadius: NoopTheme.Radius.card, style: .continuous)
        let thresholdLabel = "\(appState.stepCalibration.thresholdG.appFormatted(decimals: 3))\u{00A0}g"
        return NavigationLink {
            StepCalibrationView()
        } label: {
            SettingsRow(
                title: "Calibration des pas",
                value: thresholdLabel,
                symbol: "slider.horizontal.3"
            )
            .padding(.horizontal, NoopTheme.Space.m)
            .background(NoopTheme.card, in: shape)
            .noopContrastOutline(shape)
        }
        .buttonStyle(.pressable)
    }

    private func load() async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            let week = try await StepCounter.lastWeek()
            appState.mergeSteps(week.steps, meters: week.meters)
            loadFailed = false
        } catch {
            loadFailed = true
        }
        access = .current
    }
}

private enum StepAccess {
    case unavailable, notAsked, denied, authorized

    static var current: StepAccess {
        if !StepCounter.isAvailable { return .unavailable }
        if StepCounter.isDenied { return .denied }
        return StepCounter.isAuthorized ? .authorized : .notAsked
    }
}

private struct StepsSummary: View {
    @Environment(AppState.self) private var appState
    @State private var browse: TrendBrowse?

    var body: some View {
        let date = appState.selectedDay.date
        let value = appState.tileValue(.steps, on: date)
        let missing = value == nil ? appState.missingReason(.steps, on: date)?.label : nil
        VStack(alignment: .leading, spacing: NoopTheme.Space.m) {
            VStack(alignment: .leading, spacing: NoopTheme.Space.xs) {
                if let value {
                    HeroFigure(text: VitalsTile.steps.format(value))
                } else if let missing {
                    Text(verbatim: missing)
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(NoopTheme.textPrimary)
                }
                Text("Pas du \(DayKey.inSentence(date))")
                    .font(.subheadline)
                    .foregroundStyle(NoopTheme.textSecondary)
                if value != nil {
                    StepProvenanceBadge(date: date)
                        .padding(.top, 2)
                }
            }
            .accessibilityElement(children: .combine)

            if let goal = appState.stepGoalInUse {
                StepGoalRow(goal: goal)
            }

            TrendSection(
                series: .tile(.steps, title: VitalsTile.steps.title, startsAtZero: true) {
                    appState.tileHistory(.steps, shown: date)
                },
                date: date,
                missing: missing,
                browse: Binding(
                    get: { browse ?? TrendBrowse(opening: date, today: LocalDay.today) },
                    set: { browse = $0 }
                )
            )
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The goal the days are measured against.
private struct StepProvenanceBadge: View {
    let date: String

    @Environment(AppState.self) private var appState

    var body: some View {
        let source = appState.stepSource(on: date)
        if let label = sourceLabel(for: source) {
            Text(verbatim: label)
                .font(.caption.weight(.semibold))
                .foregroundStyle(foreground(for: source))
                .padding(.horizontal, NoopTheme.Space.s)
                .padding(.vertical, 5)
                .background(fill(for: source), in: Capsule())
                .noopContrastOutline(Capsule())
        }
    }

    private func sourceLabel(for source: StepSource) -> String? {
        switch source {
        case .phone:
            return String(localized: "Source : iPhone")
        case .strap:
            return String(localized: "Source : WHOOP 4.0")
        case .merged:
            if date == LocalDay.today {
                let added = appState.stepCalibration.mergedToday.strapAddedSteps
                if added > 0 {
                    let formattedAdded = VitalsTile.steps.format(Double(added))
                    return String(localized: "Source : iPhone + WHOOP 4.0 (+\(formattedAdded) au poignet)")
                }
            }
            return String(localized: "Source : iPhone + WHOOP 4.0")
        case .none:
            return nil
        }
    }

    private func foreground(for source: StepSource) -> Color {
        switch source {
        case .phone: NoopTheme.textSecondary
        case .strap, .merged: NoopTheme.fat
        case .none: NoopTheme.textSecondary
        }
    }

    private func fill(for source: StepSource) -> Color {
        switch source {
        case .phone: NoopTheme.card
        case .strap, .merged: NoopTheme.fat.opacity(0.14)
        case .none: NoopTheme.card
        }
    }
}

private struct StepGoalRow: View {
    let goal: StepGoal

    var body: some View {
        let title = goal.isUsual ? String(localized: "Tes pas habituels") : String(localized: "Objectif par jour")
        let value = VitalsTile.steps.format(Double(goal.steps))
        VStack(spacing: 0) {
            Hairline()
            ViewThatFits(in: .horizontal) {
                HStack(spacing: NoopTheme.Space.s) {
                    Text(verbatim: title).fixedSize()
                    Spacer(minLength: 0)
                    figure(value)
                }
                VStack(alignment: .leading, spacing: NoopTheme.Space.xxs) {
                    Text(verbatim: title)
                    figure(value)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .font(.subheadline)
            .foregroundStyle(NoopTheme.textPrimary)
            .padding(.vertical, NoopTheme.Space.s)
            Hairline()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(value)
    }

    private func figure(_ value: String) -> some View {
        Text(verbatim: value)
            .fontWeight(.semibold)
            .monospacedDigit()
    }
}

private struct StepsActivationCard: View {
    let isLoading: Bool
    let activate: () -> Void

    var body: some View {
        StepsNoticeCard(
            title: "Compte tes pas",
            message: "Vigie peut lire les pas comptés par ton iPhone. iOS te demandera ton accord."
        ) {
            Button(action: activate) {
                Text("Activer les pas")
            }
            .buttonStyle(.noopPrimary)
            .disabled(isLoading)
        }
    }
}

private struct StepsDeniedCard: View {
    @Environment(\.openURL) private var openURL

    var body: some View {
        StepsNoticeCard(
            title: "Accès aux pas refusé",
            message: "Pour l'autoriser, ouvre les réglages d'iOS, puis Vigie, et active « Mouvement et forme »."
        ) {
            Button {
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            } label: {
                Text("Ouvrir les réglages")
            }
            .buttonStyle(.noopPrimary)
        }
    }
}

private struct StepsUnavailableCard: View {
    var body: some View {
        StepsNoticeCard(
            title: "Pas de podomètre ici",
            message: "Cet appareil ne compte pas les pas."
        ) {}
    }
}

private struct StepsFailureCard: View {
    let isLoading: Bool
    let retry: () -> Void

    var body: some View {
        StepsNoticeCard(
            title: "Lecture impossible",
            message: "Ton iPhone n'a pas donné tes pas pour l'instant."
        ) {
            Button("Réessayer", action: retry)
                .buttonStyle(.noopSecondary)
            .disabled(isLoading)
        }
    }
}

private struct StepsNoticeCard<Action: View>: View {
    let title: LocalizedStringKey
    let message: LocalizedStringKey
    @ViewBuilder let action: Action

    var body: some View {
        VStack(alignment: .leading, spacing: NoopTheme.Space.s) {
            Text(title)
                .font(.headline)
                .foregroundStyle(NoopTheme.textPrimary)
            Text(message)
                .font(.subheadline)
                .foregroundStyle(NoopTheme.textSecondary)
            action
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .noopCard()
    }
}
