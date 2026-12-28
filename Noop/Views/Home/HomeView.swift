import NoopCore
import SwiftUI

/// The composable first page.
struct HomeView: View {
    @Environment(AppState.self) private var appState
    @Environment(AccessibilityOptions.self) private var options
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: NoopTheme.Space.m) {
                    VStack(spacing: 0) {
                        SharedDaySwitcher()
                        VitalsSourceLine()
                    }
                    if appState.strapStatus.state.isOnline || appState.intraday24h.totalSamples > 0 {
                        Intraday24hCard()
                    }
                    if options.simplifiedHome {
                        SimplifiedHome()
                    } else {
                        HomeBoard()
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
            .navigationTitle("Accueil")
            .toolbarTitleDisplayMode(.inline)
            .toolbar {
                SideMenuToolbarItem()
                HomeTitleToolbarItem()
                StrapBatteryToolbarItem()
            }
        }
    }
}

/// Compact strap battery pill in the top bar; hidden when no battery reading is known.
private struct StrapBatteryToolbarItem: ToolbarContent {
    @Environment(AppState.self) private var appState
    @State private var showStrap = false

    var body: some ToolbarContent {
        if let battery = appState.strapStatus.batteryPercent {
            let value = max(0, min(100, Int(battery.rounded())))
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showStrap = true
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: symbol(for: value))
                            .foregroundStyle(NoopTheme.textPrimary)
                        Text("\(value) %")
                            .font(.footnote.weight(.semibold).monospacedDigit())
                            .foregroundStyle(NoopTheme.textPrimary)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(NoopTheme.cardElevated, in: Capsule())
                }
                .buttonStyle(.pressable)
                .accessibilityLabel("Batterie du bracelet \(value) pour cent")
                .sheet(isPresented: $showStrap) {
                    StrapConnectionSheet()
                        .statusToast()
                }
            }
        }
    }

    private func symbol(for percent: Int) -> String {
        switch percent {
        case 90...: "battery.100percent"
        case 65..<90: "battery.75percent"
        case 40..<65: "battery.50percent"
        case 15..<40: "battery.25percent"
        default: "battery.0percent"
        }
    }
}

/// The large title beside the menu button: the system one would push that button to the right.
private struct HomeTitleToolbarItem: ToolbarContent {
    var body: some ToolbarContent {
        if #available(iOS 26, *) {
            ToolbarItem(placement: .topBarLeading) { title }
                .sharedBackgroundVisibility(.hidden)
        } else {
            ToolbarItem(placement: .topBarLeading) { title }
        }
        // Stands for the small title in the middle.
        ToolbarItem(placement: .principal) { Text(verbatim: "").accessibilityHidden(true) }
    }

    private var title: some View {
        Text("Accueil")
            .font(.largeTitle.weight(.bold))
            .foregroundStyle(NoopTheme.textPrimary)
            .fixedSize()
            .accessibilityAddTraits(.isHeader)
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
