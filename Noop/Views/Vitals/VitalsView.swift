import NoopCore
import SwiftUI

struct VitalsView: View {
    @Environment(AppState.self) private var appState
    @Environment(AccessibilityOptions.self) private var options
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
                    if options.simplifiedHome {
                        SimplifiedHome()
                    } else {
                        VitalsBoard()
                    }
                }
                .padding(.horizontal, NoopTheme.Space.screen)
                .padding(.bottom, NoopTheme.Space.m)
                // Figures roll when the day changes.
                .animation(reduceMotion ? nil : .snappy, value: appState.selectedDay.date)
            }
            .scrollBounceBehavior(.basedOnSize)
            .refreshable { await appState.refreshAll() }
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

/// The scores, then the chosen data tiles.
private struct VitalsBoard: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let oneColumn = dynamicTypeSize.isAccessibilitySize
        // Without WHOOP data, recovery and strain cannot exist: the phone's data moves up.
        let scores = appState.showsExamples || appState.hasWhoopData
        VStack(spacing: NoopTheme.Space.m) {
            if oneColumn {
                if scores {
                    ScoreCard(metric: .recovery)
                    ScoreCard(metric: .strain)
                    ScoreCard(metric: .sleep)
                } else {
                    StrapTile()
                    if hasSleep { ScoreCard(metric: .sleep) }
                }
            } else if scores {
                RecoveryTile()
                HStack(spacing: NoopTheme.Space.m) {
                    ScoreTile(metric: .strain)
                    ScoreTile(metric: .sleep)
                }
                .fixedSize(horizontal: false, vertical: true)
            } else {
                StrapTile()
                if hasSleep { ScoreTile(metric: .sleep) }
            }
            SessionsCard()
            VitalsTileSection(oneColumn: oneColumn)
        }
    }

    private var hasSleep: Bool {
        appState.asleepMinutes(on: appState.selectedDay.date) != nil
    }
}

private struct VitalsTileSection: View {
    let oneColumn: Bool

    @Environment(AppState.self) private var appState
    @State private var stepsAuthorized = StepCounter.isAuthorized

    var body: some View {
        VStack(spacing: NoopTheme.Space.m) {
            ForEach(VitalsTile.rows(appState.vitalsTiles, oneColumn: oneColumn), id: \.self) { row in
                HStack(spacing: NoopTheme.Space.m) {
                    ForEach(row) { tile in
                        DataTile(tile: tile, stepsAuthorized: stepsAuthorized)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            if appState.vitalsTiles.isEmpty {
                EmptyStateView(symbol: "square.grid.2x2", message: "Aucune carte sélectionnée.")
            }
            OrganizeButton()
        }
        // Permission is not observable: read it again when coming back from the steps page.
        .onAppear { stepsAuthorized = StepCounter.isAuthorized }
    }
}
