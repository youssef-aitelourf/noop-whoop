import NoopCore
import SwiftUI

struct StepsView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.scenePhase) private var scenePhase
    @State private var access = StepAccess.current
    @State private var isLoading = false
    @State private var loadFailed = false
    @State private var days = 7

    private var showsSteps: Bool { access == .authorized || !appState.stepsByDay.isEmpty }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                if showsSteps {
                    StepsSummaryCard(days: $days)
                }
                accessCard
                Text("Les pas ne comptent que quand ton iPhone est sur toi.")
                    .font(.footnote)
                    .foregroundStyle(NoopTheme.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(16)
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

private struct StepsSummaryCard: View {
    @Environment(AppState.self) private var appState
    @Binding var days: Int

    private var value: String {
        appState.tileValue(.steps, on: appState.selectedDay.date).map(VitalsTile.steps.format) ?? "–"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(value)
                    .font(.largeTitle.weight(.semibold))
                    .foregroundStyle(NoopTheme.textPrimary)
                Text("Pas du \(DayKey.inSentence(appState.selectedDay.date))")
                    .font(.subheadline)
                    .foregroundStyle(NoopTheme.textSecondary)
            }
            .accessibilityElement(children: .combine)

            PeriodPicker(days: $days)
            TrendChart(
                points: appState.trend(for: .steps, days: days),
                color: NoopTheme.strainCyan,
                label: VitalsTile.steps.title,
                format: VitalsTile.steps.format
            )
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .noopCard()
    }
}

private struct StepsActivationCard: View {
    let isLoading: Bool
    let activate: () -> Void

    var body: some View {
        StepsNoticeCard(
            title: "Compte tes pas",
            message: "Noop peut lire les pas comptés par ton iPhone. iOS te demandera ton accord."
        ) {
            Button(action: activate) {
                Text("Activer les pas")
                    .frame(maxWidth: .infinity, minHeight: 32)
                    .filledButtonLabel()
            }
            .buttonStyle(.borderedProminent)
            .disabled(isLoading)
        }
    }
}

private struct StepsDeniedCard: View {
    @Environment(\.openURL) private var openURL

    var body: some View {
        StepsNoticeCard(
            title: "Accès aux pas refusé",
            message: "Pour l'autoriser, ouvre les réglages d'iOS, puis Noop, et active « Mouvement et forme »."
        ) {
            Button {
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            } label: {
                Text("Ouvrir les réglages")
                    .frame(maxWidth: .infinity, minHeight: 32)
                    .filledButtonLabel()
            }
            .buttonStyle(.borderedProminent)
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
            Button(action: retry) {
                Text("Réessayer")
                    .frame(maxWidth: .infinity, minHeight: 32)
            }
            .buttonStyle(.bordered)
            .disabled(isLoading)
        }
    }
}

private struct StepsNoticeCard<Action: View>: View {
    let title: LocalizedStringKey
    let message: LocalizedStringKey
    @ViewBuilder let action: Action

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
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
