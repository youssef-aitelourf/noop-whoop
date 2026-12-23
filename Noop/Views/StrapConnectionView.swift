import NoopCore
import SwiftUI

// MARK: - StrapConnectionCard

struct StrapConnectionCard: View {
    @Environment(AppState.self) private var appState

    @State private var statusPulse = false
    @State private var heartPulse = false

    private var status: StrapLiveStatus { appState.strapStatus }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            liveStrapHeader
            primaryControls
            sqliteBufferStats
            pairingDisclosure
            bleLogDisclosure
        }
        .noopCard(padding: 16)
        .onAppear {
            withAnimation(.easeInOut(duration: 1.1).repeatForever(autoreverses: true)) {
                statusPulse = true
            }
            withAnimation(.easeInOut(duration: 0.55).repeatForever(autoreverses: true)) {
                heartPulse = true
            }
        }
    }

    // MARK: Live header

    private var liveStrapHeader: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 10) {
                connectionStatusBadge
                Spacer(minLength: 0)
                if let name = status.peripheralName, status.state.isOnline {
                    Text(name)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(NoopTheme.textSecondary)
                        .lineLimit(1)
                }
            }

            if status.state.isOnline {
                liveMetricsRow
            }
        }
    }

    private var connectionStatusBadge: some View {
        let spec = badgeSpec(for: status.state)
        return HStack(spacing: 6) {
            Circle()
                .fill(spec.color)
                .frame(width: 8, height: 8)
                .opacity(spec.pulse ? (statusPulse ? 1 : 0.35) : 1)
                .scaleEffect(spec.pulse && statusPulse ? 1.25 : 1)
            Text(spec.title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(spec.color)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(spec.color.opacity(0.12))
        .clipShape(Capsule())
    }

    private var liveMetricsRow: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                heartRateBadge
                if let rr = status.liveRrMs {
                    metricPill(
                        icon: "waveform.path.ecg",
                        text: "\(rr) ms",
                        tint: NoopTheme.textSecondary
                    )
                }
                if let battery = status.batteryPercent {
                    batteryPill(percent: battery)
                }
            }

            HStack(spacing: 8) {
                if let onWrist = status.onWrist {
                    metricPill(
                        icon: onWrist ? "hand.raised.fill" : "hand.raised.slash",
                        text: onWrist ? String(localized: "Au poignet") : String(localized: "Hors poignet"),
                        tint: onWrist ? NoopTheme.recoveryGreen : NoopTheme.textMuted
                    )
                }
                if let serial = status.serialNumber, !serial.isEmpty {
                    metricPill(
                        icon: "number",
                        text: serial,
                        tint: NoopTheme.textSecondary,
                        monospaced: true
                    )
                }
            }
        }
    }

    private var heartRateBadge: some View {
        let tint = heartTint(bpm: status.liveHeartRate)
        return HStack(spacing: 6) {
            Image(systemName: "heart.fill")
                .font(.caption.weight(.bold))
                .foregroundStyle(tint)
                .scaleEffect(heartPulse ? 1.15 : 0.92)
            Text(status.liveHeartRate.map { "\($0) bpm" } ?? "— bpm")
                .font(.subheadline.weight(.bold).monospacedDigit())
                .foregroundStyle(NoopTheme.textPrimary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(tint.opacity(0.15))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(tint.opacity(heartPulse ? 0.55 : 0.2), lineWidth: 1)
        )
    }

    private func batteryPill(percent: Double) -> some View {
        let value = Int(percent.rounded())
        let symbol = batterySymbol(for: value)
        return metricPill(icon: symbol, text: "\(value)%", tint: NoopTheme.textPrimary)
    }

    private func metricPill(
        icon: String,
        text: String,
        tint: Color,
        monospaced: Bool = false
    ) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(tint)
            Text(text)
                .font(.caption.weight(.semibold))
                .modifier(MonospacedDigitModifier(enabled: monospaced))
                .foregroundStyle(NoopTheme.textSecondary)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(NoopTheme.cardElevated)
        .clipShape(Capsule())
    }

    // MARK: Controls

    private var primaryControls: some View {
        VStack(alignment: .leading, spacing: 12) {
            if status.state.isOnline {
                connectedControls
            } else {
                scanControls
                if status.state == .bluetoothUnavailable {
                    Text("Vérifie que le Bluetooth est activé et autorisé pour Noop.")
                        .font(.footnote)
                        .foregroundStyle(NoopTheme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !appState.discoveredStraps.isEmpty {
                    discoveredStrapsList
                }
            }
        }
    }

    private var scanControls: some View {
        let scanning = status.state == .scanning
        return Button {
            if scanning {
                appState.stopBluetoothScan()
            } else {
                appState.startBluetoothScan()
            }
        } label: {
            Text(scanning ? "Arrêter la recherche" : "Rechercher ma WHOOP 4.0")
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .filledButtonLabel()
        }
        .buttonStyle(.borderedProminent)
        .tint(scanning ? NoopTheme.recoveryYellow : NoopTheme.strainCyan)
        .disabled(status.state == .bluetoothUnavailable)
    }

    private var discoveredStrapsList: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Bracelets détectés")
                .font(.caption.weight(.semibold))
                .foregroundStyle(NoopTheme.textMuted)

            ForEach(appState.discoveredStraps) { strap in
                discoveredStrapRow(strap)
            }
        }
    }

    private func discoveredStrapRow(_ strap: DiscoveredStrap) -> some View {
        HStack(spacing: 10) {
            Image(systemName: rssiSymbol(for: strap.rssi))
                .font(.body.weight(.medium))
                .foregroundStyle(rssiColor(for: strap.rssi))
                .frame(width: 28)

            VStack(alignment: .leading, spacing: 2) {
                Text(strap.name)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(NoopTheme.textPrimary)
                    .lineLimit(1)
                Text("\(strap.rssi) dBm")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(NoopTheme.textMuted)
            }

            Spacer(minLength: 8)

            Button {
                appState.connectStrap(strap.id)
            } label: {
                Text("Connecter")
                    .font(.caption.weight(.bold))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
            }
            .buttonStyle(.bordered)
            .tint(NoopTheme.recoveryGreen)
        }
        .padding(12)
        .background(NoopTheme.cardElevated)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private var connectedControls: some View {
        VStack(spacing: 10) {
            Button {
                appState.triggerHistorySync()
            } label: {
                HStack(spacing: 8) {
                    if status.state == .syncingHistory {
                        ProgressView()
                            .controlSize(.small)
                    }
                    Text("Synchroniser la mémoire du bracelet")
                        .font(.subheadline.weight(.semibold))
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .filledButtonLabel()
            }
            .buttonStyle(.borderedProminent)
            .tint(NoopTheme.strainCyan)
            .disabled(status.state == .syncingHistory)

            HStack(spacing: 10) {
                Button {
                    appState.disconnectStrap()
                } label: {
                    Text("Déconnecter")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                }
                .buttonStyle(.bordered)
                .tint(NoopTheme.textSecondary)

                Button(role: .destructive) {
                    appState.forgetStrap()
                } label: {
                    Text("Oublier le bracelet")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                }
                .buttonStyle(.bordered)
            }
        }
    }

    // MARK: SQLite stats

    private var sqliteBufferStats: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Mesures gardées sur l'iPhone")
                .font(.caption.weight(.semibold))
                .foregroundStyle(NoopTheme.textMuted)

            HStack(alignment: .firstTextBaseline, spacing: 16) {
                statItem(
                    label: String(localized: "Échantillons"),
                    value: "\(status.totalStoredSamples)"
                )
                statItem(
                    label: String(localized: "Session"),
                    value: "+\(status.historyRecordsSyncedThisSession)"
                )
            }

            if let lastSync = status.lastHistorySyncAt {
                Text("Dernière synchro mémoire : \(relative(lastSync))")
                    .font(.caption2)
                    .foregroundStyle(NoopTheme.textSecondary)
            } else {
                Text("Aucune synchro mémoire pour l’instant.")
                    .font(.caption2)
                    .foregroundStyle(NoopTheme.textMuted)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(NoopTheme.cardElevated)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func statItem(label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.caption2)
                .foregroundStyle(NoopTheme.textMuted)
            Text(value)
                .font(.title3.weight(.bold).monospacedDigit())
                .foregroundStyle(NoopTheme.textPrimary)
        }
    }

    // MARK: Disclosures

    private var pairingDisclosure: some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: 10) {
                pairingStep(
                    number: 1,
                    text: String(localized: """
                    Fermer complètement l’app officielle WHOOP (et oublier le bracelet dans \
                    Réglages iOS → Bluetooth s’il était déjà appairé).
                    """)
                )
                pairingStep(
                    number: 2,
                    text: String(localized: """
                    Retirer le bracelet et tapoter fermement le dessus jusqu’à ce que la LED \
                    clignote en bleu (mode appairage).
                    """)
                )
                pairingStep(
                    number: 3,
                    text: String(localized: """
                    Cliquer sur « Rechercher ma WHOOP 4.0 » ci-dessus — la reconnexion et la \
                    synchro en arrière-plan seront ensuite automatiques.
                    """)
                )
            }
            .padding(.top, 8)
        } label: {
            Text("Mode d’emploi appairage")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(NoopTheme.textPrimary)
        }
        .tint(NoopTheme.strainCyan)
    }

    private func pairingStep(number: Int, text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text("\(number)")
                .font(.caption.weight(.bold).monospacedDigit())
                .foregroundStyle(NoopTheme.strainCyan)
                .frame(width: 22, height: 22)
                .background(NoopTheme.strainCyan.opacity(0.15))
                .clipShape(Circle())
            Text(text)
                .font(.caption)
                .foregroundStyle(NoopTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var bleLogDisclosure: some View {
        DisclosureGroup {
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    if status.recentLogs.isEmpty {
                        Text("Aucun événement BLE pour l’instant.")
                            .font(.caption2)
                            .foregroundStyle(NoopTheme.textMuted)
                    } else {
                        ForEach(Array(status.recentLogs.enumerated()), id: \.offset) { _, line in
                            Text(line)
                                .font(.system(.caption2, design: .monospaced))
                                .foregroundStyle(NoopTheme.recoveryGreen.opacity(0.9))
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                .padding(10)
            }
            .frame(maxHeight: 200)
            .background(Color(hex: 0x050608))
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(NoopTheme.border, lineWidth: 1)
            )
            .padding(.top, 8)
        } label: {
            Text("Messages techniques du bracelet")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(NoopTheme.textPrimary)
        }
        .tint(NoopTheme.strainCyan)
    }

    // MARK: Helpers

    private struct BadgeSpec {
        let title: String
        let color: Color
        let pulse: Bool
    }

    private func badgeSpec(for state: StrapConnectionState) -> BadgeSpec {
        switch state {
        case .connected:
            BadgeSpec(title: String(localized: "Connecté"), color: NoopTheme.recoveryGreen, pulse: true)
        case .syncingHistory:
            BadgeSpec(title: String(localized: "Synchro mémoire…"), color: NoopTheme.strainCyan, pulse: true)
        case .scanning:
            BadgeSpec(title: String(localized: "Recherche…"), color: NoopTheme.recoveryYellow, pulse: true)
        case .connecting:
            BadgeSpec(title: String(localized: "Connexion…"), color: NoopTheme.recoveryYellow, pulse: true)
        case .handshaking:
            BadgeSpec(title: String(localized: "Initialisation…"), color: NoopTheme.recoveryYellow, pulse: true)
        case .disconnected, .bluetoothUnavailable:
            BadgeSpec(title: String(localized: "Déconnecté"), color: NoopTheme.textMuted, pulse: false)
        }
    }

    private func heartTint(bpm: Int?) -> Color {
        guard let bpm else { return NoopTheme.textMuted }
        if bpm >= 100 { return NoopTheme.recoveryRed }
        if bpm >= 75 { return NoopTheme.recoveryGreen }
        return NoopTheme.recoveryGreen
    }

    private func batterySymbol(for percent: Int) -> String {
        switch percent {
        case 90...: "battery.100percent"
        case 65..<90: "battery.75percent"
        case 40..<65: "battery.50percent"
        case 15..<40: "battery.25percent"
        default: "battery.0percent"
        }
    }

    private func rssiSymbol(for rssi: Int) -> String {
        if rssi >= -65 { return "wifi" }
        return "antenna.radiowaves.left.and.right"
    }

    private func rssiColor(for rssi: Int) -> Color {
        if rssi >= -60 { return NoopTheme.recoveryGreen }
        if rssi >= -75 { return NoopTheme.recoveryYellow }
        return NoopTheme.textMuted
    }

    private func relative(_ date: Date) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = AppLocale.current
        formatter.unitsStyle = .full
        return formatter.localizedString(for: date, relativeTo: Date())
    }
}

private struct MonospacedDigitModifier: ViewModifier {
    let enabled: Bool

    func body(content: Content) -> some View {
        if enabled {
            content.monospaced()
        } else {
            content.monospacedDigit()
        }
    }
}

// MARK: - StrapConnectionSheet

struct StrapConnectionSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                StrapConnectionCard()
                    .padding(16)
            }
            .background(NoopTheme.background)
            .navigationTitle("WHOOP 4.0 · Bluetooth")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Fermer") {
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
        }
    }
}