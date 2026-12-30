import NoopCore
import SwiftUI

// MARK: - StrapConnectionCard

struct StrapConnectionCard: View {
    @Environment(AppState.self) private var appState

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var statusPulse = false
    @State private var heartPulse = false

    private var status: StrapLiveStatus { appState.strapStatus }

    var body: some View {
        VStack(alignment: .leading, spacing: NoopTheme.Space.m) {
            liveStrapHeader
            primaryControls
            serverUploadControl
            sqliteBufferStats
            pairingDisclosure
            bleLogDisclosure
        }
        .noopCard()
        .onAppear {
            guard !reduceMotion else { return }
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
        VStack(alignment: .leading, spacing: NoopTheme.Space.s) {
            HStack(alignment: .center, spacing: NoopTheme.Space.s) {
                connectionStatusBadge
                Spacer(minLength: 0)
                if let name = status.peripheralName, status.state.isOnline {
                    Text(name)
                        .font(.footnote)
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
        let pulses = spec.pulse && !reduceMotion
        return HStack(spacing: NoopTheme.Space.xs) {
            Circle()
                .fill(spec.color)
                .frame(width: 8, height: 8)
                .opacity(pulses && !statusPulse ? 0.35 : 1)
                .scaleEffect(pulses && statusPulse ? 1.25 : 1)
            Text(spec.title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(spec.color)
        }
        .padding(.horizontal, NoopTheme.Space.s)
        .padding(.vertical, NoopTheme.Space.xs)
        .background(spec.color.opacity(0.12), in: Capsule())
        .accessibilityElement(children: .combine)
    }

    private var liveMetricsRow: some View {
        ViewThatFits(in: .horizontal) {
            VStack(alignment: .leading, spacing: NoopTheme.Space.xs) {
                HStack(spacing: NoopTheme.Space.xs) { liveMetrics }
                HStack(spacing: NoopTheme.Space.xs) { deviceMetrics }
            }
            VStack(alignment: .leading, spacing: NoopTheme.Space.xs) {
                liveMetrics
                deviceMetrics
            }
        }
    }

    @ViewBuilder
    private var liveMetrics: some View {
        heartRateBadge
        if let rr = status.liveRrMs {
            metricPill(icon: "waveform.path.ecg", text: "\(rr) ms", tint: NoopTheme.textSecondary)
        }
        if let battery = status.batteryPercent {
            batteryPill(percent: battery)
        }
    }

    @ViewBuilder
    private var deviceMetrics: some View {
        if let onWrist = status.onWrist {
            metricPill(
                icon: onWrist ? "hand.raised.fill" : "hand.raised.slash",
                text: onWrist ? String(localized: "Au poignet") : String(localized: "Hors poignet"),
                tint: onWrist ? NoopTheme.recoveryGreen : NoopTheme.textMuted
            )
        }
        if let serial = status.serialNumber, !serial.isEmpty {
            metricPill(icon: "number", text: serial, tint: NoopTheme.textSecondary, monospaced: true)
        }
    }

    private var heartRateBadge: some View {
        let tint = heartTint(bpm: status.liveHeartRate)
        return HStack(spacing: NoopTheme.Space.xs) {
            Image(systemName: "heart.fill")
                .font(.footnote.weight(.bold))
                .foregroundStyle(tint)
                .scaleEffect(reduceMotion ? 1 : (heartPulse ? 1.15 : 0.92))
                .accessibilityHidden(true)
            Text(status.liveHeartRate.map { "\($0) bpm" } ?? "— bpm")
                .font(.subheadline.weight(.bold).monospacedDigit())
                .foregroundStyle(NoopTheme.textPrimary)
        }
        .padding(.horizontal, NoopTheme.Space.s)
        .padding(.vertical, NoopTheme.Space.xs)
        .background(tint.opacity(0.15), in: Capsule())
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
        HStack(spacing: NoopTheme.Space.xxs) {
            Image(systemName: icon)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(tint)
                .accessibilityHidden(true)
            Text(text)
                .font(.footnote.weight(.semibold))
                .modifier(MonospacedDigitModifier(enabled: monospaced))
                .foregroundStyle(NoopTheme.textSecondary)
        }
        .padding(.horizontal, NoopTheme.Space.s)
        .padding(.vertical, NoopTheme.Space.xs)
        .background(NoopTheme.cardElevated, in: Capsule())
    }

    // MARK: Controls

    private var primaryControls: some View {
        VStack(alignment: .leading, spacing: 12) {
            if status.state.isOnline {
                connectedControls
            } else {
                if status.pairingRefused { pairingRefusedNote }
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

    private var pairingRefusedNote: some View {
        VStack(alignment: .leading, spacing: NoopTheme.Space.xxs) {
            Text("Le bracelet refuse l’appairage")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(NoopTheme.textPrimary)
            Text("Ferme l’app WHOOP et suis le mode d’emploi ci-dessous, puis relance la recherche.")
                .font(.footnote)
                .foregroundStyle(NoopTheme.textSecondary)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(NoopTheme.Space.s)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            NoopTheme.cardElevated,
            in: RoundedRectangle(cornerRadius: NoopTheme.Radius.inner, style: .continuous)
        )
        .accessibilityElement(children: .combine)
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
        }
        .buttonStyle(scanning ? .noopSecondary : .noopPrimary)
        .disabled(status.state == .bluetoothUnavailable)
    }

    private var discoveredStrapsList: some View {
        VStack(alignment: .leading, spacing: NoopTheme.Space.xs) {
            Text("Bracelets détectés")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(NoopTheme.textSecondary)

            ForEach(appState.discoveredStraps) { strap in
                discoveredStrapRow(strap)
            }
        }
    }

    private func discoveredStrapRow(_ strap: DiscoveredStrap) -> some View {
        HStack(spacing: NoopTheme.Space.s) {
            Image(systemName: rssiSymbol(for: strap.rssi))
                .font(.body.weight(.medium))
                .foregroundStyle(rssiColor(for: strap.rssi))
                .frame(minWidth: 28)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: NoopTheme.Space.xxs) {
                Text(strap.name)
                    .font(.body)
                    .foregroundStyle(NoopTheme.textPrimary)
                    .lineLimit(1)
                Text("\(strap.rssi) dBm")
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(NoopTheme.textSecondary)
            }

            Spacer(minLength: NoopTheme.Space.xs)

            Button {
                appState.connectStrap(strap.id)
            } label: {
                Text("Connecter")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(NoopTheme.accent)
                    .padding(.horizontal, NoopTheme.Space.m)
                    .frame(minHeight: 44)
                    .background(NoopTheme.card, in: Capsule())
            }
            .buttonStyle(.pressable)
        }
        .padding(NoopTheme.Space.s)
        .background(
            NoopTheme.cardElevated,
            in: RoundedRectangle(cornerRadius: NoopTheme.Radius.inner, style: .continuous)
        )
    }

    private var connectedControls: some View {
        VStack(spacing: NoopTheme.Space.xs) {
            Button {
                appState.triggerHistorySync()
            } label: {
                HStack(spacing: NoopTheme.Space.xs) {
                    if status.state == .syncingHistory {
                        ProgressView()
                            .controlSize(.small)
                    }
                    Text("Synchroniser la mémoire du bracelet")
                }
            }
            .buttonStyle(.noopPrimary)
            .disabled(status.state == .syncingHistory)

            Button("Déconnecter") {
                appState.disconnectStrap()
            }
            .buttonStyle(.noopSecondary)

            Button("Oublier le bracelet", role: .destructive) {
                appState.forgetStrap()
            }
            .buttonStyle(.noopDestructive)
        }
    }

    private var serverUploadControl: some View {
        let raw = appState.rawData
        let pending = raw.waitingLight.files + raw.waitingHeavy.files
        let connected = appState.nutrition.isConnected
        return VStack(alignment: .leading, spacing: NoopTheme.Space.xxs) {
            Button {
                Task { await raw.sendNow() }
            } label: {
                HStack(spacing: NoopTheme.Space.xs) {
                    if raw.isSending {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Image(systemName: "icloud.and.arrow.up")
                    }
                    Text("Envoyer les données au serveur")
                    if pending > 0 {
                        Text(verbatim: "(\(pending))")
                            .monospacedDigit()
                            .foregroundStyle(NoopTheme.textSecondary)
                    }
                }
            }
            .buttonStyle(.noopSecondary)
            .disabled(raw.isSending || !connected)

            if !connected {
                Text("Connecte ton compte Noop dans Réglages pour envoyer vers le serveur.")
                    .font(.caption)
                    .foregroundStyle(NoopTheme.textSecondary)
            } else if let sentAt = raw.lastSentAt {
                Text("Dernier envoi : \(sentAt.formatted(date: .omitted, time: .shortened))")
                    .font(.caption)
                    .foregroundStyle(NoopTheme.textSecondary)
            }
        }
    }

    // MARK: SQLite stats

    private var sqliteBufferStats: some View {
        VStack(alignment: .leading, spacing: NoopTheme.Space.xs) {
            Text("Mesures gardées sur l'iPhone")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(NoopTheme.textSecondary)

            HStack(alignment: .firstTextBaseline, spacing: NoopTheme.Space.m) {
                statItem(
                    label: String(localized: "Échantillons"),
                    value: "\(status.totalStoredSamples)"
                )
                statItem(
                    label: String(localized: "Session"),
                    value: "+\(status.historyRecordsSyncedThisSession)"
                )
            }

            Group {
                if let lastSync = status.lastHistorySyncAt {
                    Text("Dernière synchro mémoire : \(relative(lastSync))")
                } else {
                    Text("Aucune synchro mémoire pour l’instant.")
                }
            }
            .font(.footnote)
            .foregroundStyle(NoopTheme.textSecondary)
        }
        .padding(NoopTheme.Space.s)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            NoopTheme.cardElevated,
            in: RoundedRectangle(cornerRadius: NoopTheme.Radius.inner, style: .continuous)
        )
    }

    private func statItem(label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: NoopTheme.Space.xxs) {
            Text(label)
                .font(.footnote)
                .foregroundStyle(NoopTheme.textSecondary)
            Text(value)
                .font(.title3.weight(.semibold).monospacedDigit())
                .foregroundStyle(NoopTheme.textPrimary)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: Disclosures

    private var pairingDisclosure: some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: NoopTheme.Space.s) {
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
            .padding(.top, NoopTheme.Space.xs)
        } label: {
            Text("Mode d’emploi appairage")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(NoopTheme.textPrimary)
                .frame(minHeight: 44)
        }
    }

    private func pairingStep(number: Int, text: String) -> some View {
        HStack(alignment: .top, spacing: NoopTheme.Space.s) {
            Text("\(number)")
                .font(.footnote.weight(.bold).monospacedDigit())
                .foregroundStyle(NoopTheme.textPrimary)
                .padding(NoopTheme.Space.xxs)
                .frame(minWidth: 24, minHeight: 24)
                .background(NoopTheme.track, in: Capsule())
            Text(text)
                .font(.footnote)
                .foregroundStyle(NoopTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    private var bleLogDisclosure: some View {
        DisclosureGroup {
            ScrollView {
                VStack(alignment: .leading, spacing: NoopTheme.Space.xxs) {
                    if status.recentLogs.isEmpty {
                        Text("Aucun événement BLE pour l’instant.")
                            .font(.footnote)
                            .foregroundStyle(NoopTheme.textSecondary)
                    } else {
                        ForEach(Array(status.recentLogs.enumerated()), id: \.offset) { _, line in
                            Text(line)
                                .font(.system(.footnote, design: .monospaced))
                                .foregroundStyle(NoopTheme.textSecondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                .padding(NoopTheme.Space.s)
            }
            .frame(maxHeight: 200)
            .background(
                NoopTheme.cardElevated,
                in: RoundedRectangle(cornerRadius: NoopTheme.Radius.small, style: .continuous)
            )
            .padding(.top, NoopTheme.Space.xs)
        } label: {
            Text("Messages techniques du bracelet")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(NoopTheme.textPrimary)
                .frame(minHeight: 44)
        }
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
                    .padding(.horizontal, NoopTheme.Space.screen)
                    .padding(.vertical, NoopTheme.Space.m)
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