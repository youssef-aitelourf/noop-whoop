import NoopCore
import SwiftUI

struct VitalsView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: NoopTheme.Space.m) {
                    VStack(spacing: 0) {
                        DaySwitcher(
                            date: appState.selectedDay.date,
                            canGoBack: appState.canGoToPreviousDay,
                            canGoForward: appState.canGoToNextDay
                        ) { offset in
                            if offset < 0 { appState.goToPreviousDay() } else { appState.goToNextDay() }
                        }
                        VitalsSourceLine()
                    }
                    VitalsScoresCard(day: appState.selectedDay)
                    VitalsTileSection()
                }
                .padding(.horizontal, NoopTheme.Space.screen)
                .padding(.bottom, NoopTheme.Space.m)
                // Figures roll when the day changes.
                .animation(reduceMotion ? nil : .snappy, value: appState.selectedDay.date)
            }
            .scrollBounceBehavior(.basedOnSize)
            .background(NoopTheme.background.ignoresSafeArea())
            .navigationTitle("Vitals")
            .toolbarTitleDisplayMode(.inlineLarge)
            .toolbar { SettingsToolbarItem() }
        }
    }
}

/// Where the figures come from: example data, or the state of the strap.
private struct VitalsSourceLine: View {
    @Environment(AppState.self) private var appState
    @State private var showStrap = false

    var body: some View {
        Button {
            showStrap = true
        } label: {
            Text(text)
                .font(.footnote)
                .foregroundStyle(NoopTheme.textSecondary)
                .multilineTextAlignment(.center)
                // The short example label stays on one line; the strap status may take two.
                .lineLimit(appState.snapshot.mode == .synthetic ? 1 : nil)
                .minimumScaleFactor(0.6)
                .padding(.horizontal, NoopTheme.Space.s)
                .padding(.vertical, NoopTheme.Space.xs)
                .background(
                    NoopTheme.card,
                    in: RoundedRectangle(cornerRadius: NoopTheme.Radius.inner, style: .continuous)
                )
                .frame(minHeight: 44)
        }
        .buttonStyle(.pressable)
        .accessibilityHint("Ouvre la page du bracelet")
        .sheet(isPresented: $showStrap) {
            StrapConnectionSheet()
                .statusToast()
        }
    }

    private var text: String {
        guard appState.snapshot.mode != .synthetic else { return String(localized: "Données d'exemple") }
        let status = appState.strapStatus
        var parts = [stateText(status.state)]
        if status.state.isOnline {
            if let heartRate = status.liveHeartRate, heartRate > 0 {
                parts.append(String(localized: "\(heartRate) bpm"))
            }
            if let battery = status.batteryPercent {
                parts.append(String(localized: "batterie \(Int(battery.rounded())) %"))
            }
        }
        return parts.joined(separator: " · ")
    }

    private func stateText(_ state: StrapConnectionState) -> String {
        switch state {
        case .bluetoothUnavailable: String(localized: "Bluetooth indisponible")
        case .disconnected: String(localized: "Bracelet non connecté")
        case .scanning: String(localized: "Recherche du bracelet…")
        case .connecting: String(localized: "Connexion au bracelet…")
        case .handshaking: String(localized: "Préparation du bracelet…")
        case .connected: String(localized: "Bracelet connecté")
        case .syncingHistory: String(localized: "Synchronisation du bracelet…")
        }
    }
}

private struct VitalsScoresCard: View {
    let day: DaySummary

    var body: some View {
        VStack(spacing: 0) {
            ForEach(VitalsMetric.allCases) { metric in
                VitalsMetricRow(metric: metric, day: day)
            }
        }
        // With the padding of the rows, 20 pt all around.
        .padding(.vertical, NoopTheme.Space.xs)
        .padding(.horizontal, NoopTheme.Space.screen)
        .noopCard(padding: 0)
    }
}

private struct VitalsMetricRow: View {
    let metric: VitalsMetric
    let day: DaySummary

    @ScaledMetric(relativeTo: .largeTitle) private var figureSize: CGFloat = 48

    var body: some View {
        NavigationLink {
            MetricDetailView(metric: metric)
        } label: {
            VStack(alignment: .leading, spacing: NoopTheme.Space.xs) {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline) {
                        name
                        Spacer(minLength: NoopTheme.Space.s)
                        value
                    }
                    VStack(alignment: .leading, spacing: NoopTheme.Space.xxs) {
                        name
                        value
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                ThinBar(fraction: fraction, color: metric.color(for: day))
            }
            .padding(.vertical, NoopTheme.Space.s)
        }
        .buttonStyle(.pressable)
    }

    private var name: some View {
        Text(metric.title)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(NoopTheme.textSecondary)
    }

    @ViewBuilder
    private var value: some View {
        switch VitalsReader.reading(metric, in: day) {
        case .value(let score):
            Text(metric.format(score))
                .font(.system(size: figureSize, weight: .semibold))
                .monospacedDigit()
                .tracking(-1)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .contentTransition(.numericText(value: score))
                .foregroundStyle(NoopTheme.textPrimary)
        case .pending:
            placeholder("En attente")
        case .missing:
            placeholder("Pas de données")
        }
    }

    private var fraction: Double {
        guard case .value(let score) = VitalsReader.reading(metric, in: day) else { return 0 }
        return VitalsReader.fraction(metric, value: score)
    }

    private func placeholder(_ text: LocalizedStringKey) -> some View {
        Text(text)
            .font(.body)
            .foregroundStyle(NoopTheme.textSecondary)
    }
}

private struct VitalsTileSection: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var showEditor = false
    @State private var stepsAuthorized = StepCounter.isAuthorized

    var body: some View {
        VStack(alignment: .leading, spacing: NoopTheme.Space.xs) {
            header
            if appState.vitalsTiles.isEmpty {
                EmptyStateView(
                    symbol: "square.grid.2x2",
                    message: "Aucune carte sélectionnée.",
                    actionTitle: "Modifier"
                ) { showEditor = true }
                .noopCard()
            } else {
                grid
            }
        }
        // Permission is not observable: read it again when coming back from the steps page.
        .onAppear { stepsAuthorized = StepCounter.isAuthorized }
        .sheet(isPresented: $showEditor) {
            TileEditorView()
        }
    }

    private var header: some View {
        HStack {
            Text("Données")
                .font(.title3.weight(.semibold))
                .foregroundStyle(NoopTheme.textPrimary)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            Button {
                showEditor = true
            } label: {
                Text("Modifier")
                    .font(.subheadline.weight(.semibold))
                    .frame(minWidth: 44, minHeight: 44, alignment: .trailing)
                    .contentShape(Rectangle())
            }
        }
    }

    private var grid: some View {
        let column = GridItem(.flexible(), spacing: NoopTheme.Space.m)
        let columns = Array(repeating: column, count: dynamicTypeSize.isAccessibilitySize ? 1 : 2)
        return LazyVGrid(columns: columns, spacing: NoopTheme.Space.m) {
            ForEach(appState.vitalsTiles) { tile in
                VitalsTileCard(
                    tile: tile,
                    value: appState.tileValue(tile, on: appState.selectedDay.date),
                    stepsAuthorized: stepsAuthorized
                )
            }
        }
    }
}

private struct VitalsTileCard: View {
    let tile: VitalsTile
    let value: Double?
    let stepsAuthorized: Bool

    @Environment(AppState.self) private var appState

    var body: some View {
        NavigationLink {
            destination
        } label: {
            VStack(alignment: .leading, spacing: NoopTheme.Space.xs) {
                Image(systemName: tile.symbol)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(tile.color)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: NoopTheme.Space.xxs) {
                    Text(valueText)
                        .font(.title2.weight(.semibold))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .foregroundStyle(NoopTheme.textPrimary)
                    Text(title)
                        .font(.footnote)
                        .foregroundStyle(NoopTheme.textSecondary)
                }
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .noopCard()
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(title)
        .accessibilityValue(value == nil && !needsActivation ? String(localized: "Pas de données") : valueText)
    }

    private var title: String {
        if tile == .hrv { return appState.hrvTitle(on: appState.selectedDay.date) }
        guard tile == .calories, appState.energyBurned(on: appState.selectedDay.date)?.isEstimated == true
        else { return tile.title }
        return String(localized: "kcal estimées")
    }

    private var needsActivation: Bool {
        // With Apple Health sync there is nothing to activate, even on a day without steps.
        tile == .steps && value == nil && !stepsAuthorized
            && !(appState.healthKit.isEnabled && appState.healthKit.syncSteps)
    }

    private var valueText: String {
        if needsActivation { return String(localized: "Activer") }
        return value.map(tile.format) ?? "–"
    }

    @ViewBuilder
    private var destination: some View {
        switch tile {
        case .weight: WeightView()
        case .steps: StepsView()
        case .calories: EnergyView(date: appState.selectedDay.date)
        default: TileDetailView(tile: tile)
        }
    }
}
