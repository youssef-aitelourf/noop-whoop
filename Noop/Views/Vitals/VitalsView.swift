import NoopCore
import SwiftUI

struct VitalsView: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                VitalsTitleRow()
                    .padding(.horizontal, 20)
                ScrollView {
                    VStack(spacing: 0) {
                        VitalsDayRow()
                        VitalsSourceLine()
                        ForEach(VitalsMetric.allCases) { metric in
                            VitalsMetricRow(metric: metric, day: appState.selectedDay)
                        }
                        VitalsTileSection()
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 16)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
            .background(NoopTheme.background.ignoresSafeArea())
            // Names the back button of pushed pages; the bar itself is hidden here.
            .navigationTitle("Vitals")
            .toolbar(.hidden, for: .navigationBar)
        }
    }
}

private struct VitalsTitleRow: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        HStack {
            Text("Vitals")
                .font(.title.bold())
                .foregroundStyle(NoopTheme.textPrimary)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            Button {
                appState.showSettings = true
            } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.title3)
                    .foregroundStyle(NoopTheme.textPrimary)
                    .frame(minWidth: 44, minHeight: 44, alignment: .trailing)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Réglages")
        }
    }
}

private struct VitalsDayRow: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        HStack {
            arrow("chevron.left", label: "Jour précédent", enabled: appState.canGoToPreviousDay) {
                appState.goToPreviousDay()
            }
            Text(DayKey.long(appState.selectedDay.date))
                .font(.subheadline)
                .foregroundStyle(NoopTheme.textSecondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
            arrow("chevron.right", label: "Jour suivant", enabled: appState.canGoToNextDay) {
                appState.goToNextDay()
            }
        }
    }

    private func arrow(
        _ symbol: String,
        label: LocalizedStringKey,
        enabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .foregroundStyle(enabled ? NoopTheme.textPrimary : NoopTheme.separator)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .disabled(!enabled)
        .accessibilityLabel(label)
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
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
        }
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

private struct VitalsMetricRow: View {
    let metric: VitalsMetric
    let day: DaySummary

    var body: some View {
        NavigationLink {
            MetricDetailView(metric: metric)
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline) {
                        name
                        Spacer(minLength: 12)
                        value
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        name
                        value
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                ThinBar(fraction: fraction, color: metric.color(for: day))
            }
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var name: some View {
        Text(metric.title)
            .font(.body)
            .foregroundStyle(NoopTheme.textPrimary)
    }

    @ViewBuilder
    private var value: some View {
        switch VitalsReader.reading(metric, in: day) {
        case .value(let score):
            Text(metric.format(score))
                .font(.title2.weight(.semibold).monospacedDigit())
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
        VStack(alignment: .leading, spacing: 8) {
            header
            if appState.vitalsTiles.isEmpty {
                Text("Aucune carte sélectionnée.")
                    .font(.subheadline)
                    .foregroundStyle(NoopTheme.textSecondary)
            } else {
                grid
            }
        }
        .padding(.top, 12)
        // Permission is not observable: read it again when coming back from the steps page.
        .onAppear { stepsAuthorized = StepCounter.isAuthorized }
        .sheet(isPresented: $showEditor) {
            TileEditorView()
        }
    }

    private var header: some View {
        HStack {
            Text("Données")
                .font(.headline)
                .foregroundStyle(NoopTheme.textPrimary)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            Button {
                showEditor = true
            } label: {
                Text("Modifier")
                    .font(.subheadline)
                    .foregroundStyle(NoopTheme.textSecondary)
                    .frame(minWidth: 44, minHeight: 44, alignment: .trailing)
                    .contentShape(Rectangle())
            }
        }
    }

    private var grid: some View {
        let column = GridItem(.flexible(), spacing: 10)
        let columns = Array(repeating: column, count: dynamicTypeSize.isAccessibilitySize ? 1 : 2)
        return LazyVGrid(columns: columns, spacing: 10) {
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
            VStack(alignment: .leading, spacing: 0) {
                Text(valueText)
                    .font(.custom("AvenirNextCondensed-Bold", size: 30, relativeTo: .title))
                    .monospacedDigit()
                    .foregroundStyle(NoopTheme.textPrimary)
                Text(title)
                    .font(.custom("AvenirNextCondensed-Regular", size: 17, relativeTo: .body))
                    .foregroundStyle(NoopTheme.textSecondary)
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(NoopTheme.card, in: shape)
            .overlay(shape.strokeBorder(NoopTheme.separator, lineWidth: 1))
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityValue(value == nil && !needsActivation ? String(localized: "Pas de données") : valueText)
    }

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: 18, style: .continuous)
    }

    private var title: String {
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
