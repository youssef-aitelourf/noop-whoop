import NoopCore
import SwiftUI

/// The composable first page.
struct HomeView: View {
    @Environment(AppState.self) private var appState
    @Environment(AccessibilityOptions.self) private var options
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Here, not in the toolbar item: the item goes away when the battery is unknown, the sheet must not.
    @State private var showStrap = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: NoopTheme.Space.m) {
                    VitalsSourceLine()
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
            .background(DayMomentBackground(page: .home))
            .navigationTitle("")
            .toolbarTitleDisplayMode(.inline)
            .toolbar {
                SideMenuToolbarItem()
                ToolbarItem(placement: .principal) {
                    ToolbarDaySwitcher()
                }
                StrapBatteryToolbarItem(showStrap: $showStrap)
            }
            .noopTranslucentTopBar()
            .sheet(isPresented: $showStrap) {
                StrapConnectionSheet()
                    .statusToast()
            }
        }
    }
}

/// Strap battery in the top-right bar: a round button, the size of the "+" on Activité, with the percent
/// written inside the battery (sketch croquis-batterie). Hidden when no battery reading is known.
private struct StrapBatteryToolbarItem: ToolbarContent {
    @Environment(AppState.self) private var appState
    @Binding var showStrap: Bool

    var body: some ToolbarContent {
        if let level = BatteryLevel(appState.strapStatus.batteryPercent) {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showStrap = true
                } label: {
                    // Always an image: a bar button made of text is drawn as a wide capsule (see SideMenu).
                    Image(systemName: "plus")
                        .opacity(0)
                        .overlay { BatteryGlyph(level: level) }
                        .noopToolbarCircle()
                }
                // The figure stays small at every text size: a long press shows it large.
                .accessibilityShowsLargeContentViewer {
                    Label("Batterie du bracelet \(level.percent) pour cent", systemImage: "battery.100percent")
                }
                .accessibilityLabel("Batterie du bracelet \(level.percent) pour cent")
                .accessibilityHint("Ouvre la page du bracelet")
            }
        }
    }
}

/// Where the figures come from: example data, or the state of the strap.
private struct VitalsSourceLine: View {
    @Environment(AppState.self) private var appState
    @State private var showStrap = false

    var body: some View {
        let liveBPM = appState.strapStatus.liveHeartRate ?? appState.intraday24h.latestHR
        HStack(spacing: NoopTheme.Space.xs) {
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
                    .frame(minHeight: 36)
            }
            .buttonStyle(.pressable)
            .accessibilityHint("Ouvre la page du bracelet")
            .sheet(isPresented: $showStrap) {
                StrapConnectionSheet()
                    .statusToast()
            }

            if let liveBPM {
                NavigationLink {
                    HeartRateLiveDetailView()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "heart.fill")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(NoopTheme.recoveryRed)
                        Text(verbatim: "\(liveBPM) bpm")
                            .font(.footnote.weight(.semibold).monospacedDigit())
                            .foregroundStyle(NoopTheme.textPrimary)
                    }
                    .padding(.horizontal, NoopTheme.Space.s)
                    .padding(.vertical, NoopTheme.Space.xs)
                    .background(
                        NoopTheme.card,
                        in: RoundedRectangle(cornerRadius: NoopTheme.Radius.inner, style: .continuous)
                    )
                    .frame(minHeight: 36)
                }
                .buttonStyle(.pressable)
                .accessibilityLabel("Fréquence cardiaque \(liveBPM) battements par minute")
            }
        }
    }

    private var text: String {
        guard appState.snapshot.mode != .synthetic else { return String(localized: "Données d'exemple") }
        return stateText(appState.strapStatus.state)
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

