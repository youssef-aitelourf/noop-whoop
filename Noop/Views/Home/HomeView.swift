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
            .background(DayMomentBackground())
            .navigationTitle("")
            .toolbarTitleDisplayMode(.inline)
            .toolbar {
                SideMenuToolbarItem()
                ToolbarItem(placement: .principal) {
                    ToolbarDaySwitcher()
                }
                StrapBatteryToolbarItem()
            }
            // Translucent top bar on Home only: the day gradient shows through and the
            // score rings fade under it instead of being cut by an opaque black band.
            .homeTranslucentTopBar()
        }
    }
}

/// Minimal strap battery indicator in the top-right bar; hidden when no battery reading is known.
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
                    HStack(spacing: 3) {
                        Image(systemName: symbol(for: value))
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(tint(for: value))
                        Text("\(value)%")
                            .font(.caption2.weight(.semibold).monospacedDigit())
                            .foregroundStyle(NoopTheme.textSecondary)
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .noopToolbarCapsule(NoopTheme.cardElevated.opacity(0.75))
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

    private func tint(for percent: Int) -> Color {
        switch percent {
        case ...15: NoopTheme.Tints.recoveryLow.ink
        case 16...30: NoopTheme.Tints.recoveryMedium.ink
        default: NoopTheme.textPrimary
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

private extension View {
    /// iOS 26+: no bar background, the system soft scroll-edge blur fades content under the
    /// glass items. Before iOS 26: a thin material bar.
    @ViewBuilder
    func homeTranslucentTopBar() -> some View {
        if #available(iOS 26, *) {
            toolbarBackgroundVisibility(.hidden, for: .navigationBar)
                .scrollEdgeEffectStyle(.soft, for: .top)
        } else {
            toolbarBackground(.ultraThinMaterial, for: .navigationBar)
                .toolbarBackground(.visible, for: .navigationBar)
        }
    }
}
