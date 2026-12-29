import NoopCore
import SwiftUI

/// Full live workout screen. Can be dismissed/minimized at any time without stopping the workout.
struct LiveWorkoutView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    @State private var showEndDialog = false
    @State private var showStartPicker = false
    @State private var customStartDate = Date()
    @State private var isFinishing = false

    var body: some View {
        NavigationStack {
            Group {
                if let active = appState.liveWorkout.session {
                    content(active)
                } else {
                    EmptyStateView(symbol: "figure.run", message: "Aucune activité en cours.")
                }
            }
            .background(NoopTheme.background.ignoresSafeArea())
            .navigationTitle(appState.liveWorkout.session?.sport.frenchName ?? "Activité")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        dismiss()
                    } label: {
                        Label("Réduire", systemImage: "chevron.down")
                            .font(.subheadline.weight(.semibold))
                    }
                }
            }
            .confirmationDialog(
                "Terminer l'activité ?",
                isPresented: $showEndDialog,
                titleVisibility: .visible
            ) {
                Button("Enregistrer la séance") {
                    guard !isFinishing else { return }
                    isFinishing = true
                    Task {
                        await appState.finishLiveWorkout()
                        isFinishing = false
                        dismiss()
                    }
                }
                Button("Annuler sans enregistrer", role: .destructive) {
                    appState.cancelLiveWorkout()
                    dismiss()
                }
                Button("Continuer la séance", role: .cancel) {}
            } message: {
                Text("La durée, le sport et les pas de la séance seront ajoutés à ton historique.")
            }
        }
        .onChange(of: appState.liveWorkout.isActive) { _, isActive in
            if !isActive { dismiss() }
        }
        .sheet(isPresented: $showStartPicker) {
            backdateStartSheet
        }
    }

    private var backdateStartSheet: some View {
        let now = Date()
        let earliest = now.addingTimeInterval(-4 * 3600)
        return NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: NoopTheme.Space.m) {
                    Text("Début rapide")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(NoopTheme.textSecondary)

                    HStack(spacing: NoopTheme.Space.xs) {
                        ForEach([5, 10, 15, 20, 30], id: \.self) { mins in
                            Button("-\(mins)m") {
                                let target = (appState.liveWorkout.session?.startedAt ?? now)
                                    .addingTimeInterval(-Double(mins) * 60)
                                applyBackdate(max(earliest, target))
                            }
                            .font(.subheadline.weight(.bold).monospacedDigit())
                            .foregroundStyle(NoopTheme.textPrimary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(
                                NoopTheme.cardElevated,
                                in: RoundedRectangle(cornerRadius: NoopTheme.Radius.inner, style: .continuous)
                            )
                            .buttonStyle(.pressable)
                        }
                    }

                    Text("Ou choisis l'heure exacte (24h)")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(NoopTheme.textSecondary)
                        .padding(.top, 4)

                    DatePicker(
                        "Heure de début",
                        selection: $customStartDate,
                        in: earliest...(appState.liveWorkout.session?.startedAt ?? now),
                        displayedComponents: .hourAndMinute
                    )
                    .datePickerStyle(.wheel)
                    .labelsHidden()
                    .environment(\.locale, Locale(identifier: "fr_FR"))
                    .frame(maxWidth: .infinity)
                    .background(
                        NoopTheme.card,
                        in: RoundedRectangle(cornerRadius: NoopTheme.Radius.card, style: .continuous)
                    )

                    Button {
                        applyBackdate(customStartDate)
                    } label: {
                        Text("Appliquer cette heure de début")
                            .font(.headline)
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(
                                NoopTheme.Tints.activity.ink,
                                in: RoundedRectangle(cornerRadius: NoopTheme.Radius.inner, style: .continuous)
                            )
                    }
                    .buttonStyle(.pressable)
                }
                .padding(.horizontal, NoopTheme.Space.screen)
                .padding(.vertical, NoopTheme.Space.m)
            }
            .background(NoopTheme.background.ignoresSafeArea())
            .navigationTitle("Début différé")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fermer") { showStartPicker = false }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func applyBackdate(_ target: Date) {
        showStartPicker = false
        Task {
            await appState.backdateLiveWorkoutStart(to: target)
        }
    }

    private func content(_ active: LiveWorkoutSessionState) -> some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let now = context.date
            let elapsed = active.elapsedSeconds(at: now)
            let today = LocalDay.today
            let weightKg = appState.weights.last?.kilograms
            let ageYears = appState.nutrition.profile.flatMap {
                EnergyExpenditure.age(birthDate: $0.birthDate, on: today)
            }
            let kcal = active.estimatedKilocalories(
                at: now,
                kilograms: weightKg,
                ageYears: ageYears,
                sex: appState.nutrition.profile?.sex
            )

            return ScrollView {
                VStack(spacing: NoopTheme.Space.m) {
                    heroCard(active: active, elapsed: elapsed)
                    metricsGrid(active: active, kcal: kcal)
                    if active.sport == .strength {
                        strengthRestCard(monitor: active.restMonitor)
                    }
                    zoneSummaryCard(active: active)
                    bottomButtons
                }
                .padding(.horizontal, NoopTheme.Space.screen)
                .padding(.vertical, NoopTheme.Space.m)
            }
        }
    }

    private func heroCard(active: LiveWorkoutSessionState, elapsed: TimeInterval) -> some View {
        let zone = active.currentZone ?? 0
        let zoneColor = Self.zoneColor(zone)

        return VStack(spacing: NoopTheme.Space.s) {
            Text(LiveWorkoutHomeCard.formatDuration(elapsed))
                .font(.system(size: 56, weight: .bold, design: .rounded).monospacedDigit())
                .foregroundStyle(NoopTheme.textPrimary)

            Button {
                customStartDate = active.startedAt
                showStartPicker = true
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "clock.arrow.circlepath")
                        .font(.caption2.weight(.semibold))
                    Text("Début : \(Self.formatStartClock(active.startedAt))")
                        .font(.caption.weight(.semibold).monospacedDigit())
                    Image(systemName: "pencil")
                        .font(.caption2)
                }
                .foregroundStyle(NoopTheme.textSecondary)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(NoopTheme.cardElevated, in: Capsule())
            }
            .buttonStyle(.pressable)

            HStack(spacing: NoopTheme.Space.s) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Image(systemName: "heart.fill")
                        .font(.subheadline)
                        .foregroundStyle(zoneColor)
                    Text(active.currentHR.map(String.init) ?? "—")
                        .font(.title3.weight(.bold).monospacedDigit())
                        .foregroundStyle(NoopTheme.textPrimary)
                    Text("bpm")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(NoopTheme.textSecondary)
                }

                Text(Self.zoneLabel(zone))
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(zoneColor)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(zoneColor.opacity(0.16), in: Capsule())
            }

            HStack(spacing: 4) {
                ForEach(1...5, id: \.self) { idx in
                    Capsule()
                        .fill(idx <= zone ? Self.zoneColor(idx) : NoopTheme.cardElevated)
                        .frame(height: 6)
                }
            }
            .padding(.top, 4)
        }
        .padding(NoopTheme.Space.l)
        .frame(maxWidth: .infinity)
        .background(
            NoopTheme.card,
            in: RoundedRectangle(cornerRadius: NoopTheme.Radius.card, style: .continuous)
        )
    }

    private func metricsGrid(active: LiveWorkoutSessionState, kcal: Double?) -> some View {
        HStack(spacing: NoopTheme.Space.s) {
            statTile(
                title: "Pas (séance)",
                value: "\(active.workoutSteps)",
                subtitle: "Comptage actif ✓",
                subtitleColor: NoopTheme.Tints.recoveryHigh.ink
            )
            let strainText = String(format: "%.1f", active.liveStrain)
            let energyText = kcal.map { "\(Int($0.rounded())) kcal" } ?? "—"
            let hrSub: String = {
                if let avg = active.averageHR, let max = active.maxHR {
                    return "Moy \(avg) · Max \(max)"
                }
                return "En attente du pouls"
            }()
            statTile(
                title: "Strain · Énergie",
                value: "\(strainText) · \(energyText)",
                subtitle: hrSub,
                subtitleColor: NoopTheme.textSecondary
            )
        }
    }

    private func statTile(title: String, value: String, subtitle: String, subtitleColor: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption)
                .foregroundStyle(NoopTheme.textSecondary)
            Text(value)
                .font(.title3.weight(.bold).monospacedDigit())
                .foregroundStyle(NoopTheme.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Text(subtitle)
                .font(.caption2.weight(.medium))
                .foregroundStyle(subtitleColor)
                .lineLimit(1)
        }
        .padding(NoopTheme.Space.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            NoopTheme.card,
            in: RoundedRectangle(cornerRadius: NoopTheme.Radius.card, style: .continuous)
        )
    }

    private func strengthRestCard(monitor: RestRecoveryMonitor) -> some View {
        @Bindable var live = appState.liveWorkout

        return VStack(alignment: .leading, spacing: NoopTheme.Space.s) {
            Toggle(isOn: $live.restHapticEnabled) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Vibration reprise de set")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(NoopTheme.textPrimary)
                    Text("Fait vibrer le WHOOP dès que ton pouls redescend")
                        .font(.caption)
                        .foregroundStyle(NoopTheme.textSecondary)
                }
            }
            .tint(NoopTheme.Tints.recoveryHigh.ink)

            if live.restHapticEnabled {
                Picker("Mode", selection: $live.restHapticMode) {
                    Text("Adaptatif").tag(RestHapticMode.adaptive)
                    Text("Fixe").tag(RestHapticMode.fixed)
                }
                .pickerStyle(.segmented)

                if live.restHapticMode == .fixed {
                    HStack {
                        Text("Vibrer quand FC ≤")
                            .font(.subheadline)
                            .foregroundStyle(NoopTheme.textSecondary)
                        Spacer()
                        HStack(spacing: 10) {
                            Button {
                                live.restHapticFixedBpm -= 5
                            } label: {
                                Image(systemName: "minus")
                                    .font(.subheadline.weight(.bold))
                                    .frame(width: 32, height: 32)
                                    .background(NoopTheme.cardElevated, in: RoundedRectangle(cornerRadius: 8))
                            }
                            Text("\(live.restHapticFixedBpm) bpm")
                                .font(.subheadline.weight(.bold).monospacedDigit())
                                .frame(minWidth: 68)
                            Button {
                                live.restHapticFixedBpm += 5
                            } label: {
                                Image(systemName: "plus")
                                    .font(.subheadline.weight(.bold))
                                    .frame(width: 32, height: 32)
                                    .background(NoopTheme.cardElevated, in: RoundedRectangle(cornerRadius: 8))
                            }
                        }
                    }
                    .padding(.vertical, 4)
                } else {
                    HStack {
                        Text("Cible adaptative")
                            .font(.subheadline)
                            .foregroundStyle(NoopTheme.textSecondary)
                        Spacer()
                        Text("≤ \(monitor.currentTargetBpm) bpm")
                            .font(.subheadline.weight(.bold).monospacedDigit())
                            .foregroundStyle(NoopTheme.Tints.sleep.ink)
                    }
                }

                Text(restStatusText(monitor))
                    .font(.footnote)
                    .foregroundStyle(NoopTheme.textPrimary)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        NoopTheme.cardElevated,
                        in: RoundedRectangle(cornerRadius: NoopTheme.Radius.inner, style: .continuous)
                    )

                HStack {
                    if monitor.buzzCount > 0 {
                        Text("\(monitor.buzzCount) reprise\(monitor.buzzCount > 1 ? "s" : "") signalée\(monitor.buzzCount > 1 ? "s" : "")")
                            .font(.caption)
                            .foregroundStyle(NoopTheme.textSecondary)
                    }
                    Spacer()
                    Button {
                        appState.testLiveWorkoutBuzz()
                    } label: {
                        Label("Tester la vibration", systemImage: "iphone.radiowaves.left.and.right")
                            .font(.caption.weight(.semibold))
                    }
                    .buttonStyle(.bordered)
                }
            }
        }
        .padding(NoopTheme.Space.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            NoopTheme.card,
            in: RoundedRectangle(cornerRadius: NoopTheme.Radius.card, style: .continuous)
        )
    }

    private func zoneSummaryCard(active: LiveWorkoutSessionState) -> some View {
        let total = max(1, active.zoneSeconds.reduce(0, +))
        return VStack(alignment: .leading, spacing: NoopTheme.Space.xs) {
            Text("Temps par zone")
                .font(.caption.weight(.semibold))
                .foregroundStyle(NoopTheme.textSecondary)
            ForEach((1...5).reversed(), id: \.self) { z in
                let sec = active.zoneSeconds[z]
                let frac = min(1, sec / total)
                HStack(spacing: 8) {
                    Text("Z\(z)")
                        .font(.caption2.weight(.bold).monospacedDigit())
                        .foregroundStyle(Self.zoneColor(z))
                        .frame(width: 22, alignment: .leading)
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(NoopTheme.cardElevated)
                            Capsule()
                                .fill(Self.zoneColor(z))
                                .frame(width: max(sec > 0 ? 4 : 0, geo.size.width * frac))
                        }
                    }
                    .frame(height: 8)
                    Text(LiveWorkoutHomeCard.formatDuration(sec))
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(NoopTheme.textSecondary)
                        .frame(width: 44, alignment: .trailing)
                }
            }
        }
        .padding(NoopTheme.Space.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            NoopTheme.card,
            in: RoundedRectangle(cornerRadius: NoopTheme.Radius.card, style: .continuous)
        )
    }

    private var bottomButtons: some View {
        HStack(spacing: NoopTheme.Space.s) {
            Button {
                dismiss()
            } label: {
                Text("Réduire")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(
                        NoopTheme.cardElevated,
                        in: RoundedRectangle(cornerRadius: NoopTheme.Radius.inner, style: .continuous)
                    )
            }
            .buttonStyle(.pressable)

            Button {
                showEndDialog = true
            } label: {
                Text(isFinishing ? "Enregistrement…" : "Terminer")
                    .font(.headline)
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(
                        NoopTheme.Tints.recoveryLow.ink,
                        in: RoundedRectangle(cornerRadius: NoopTheme.Radius.inner, style: .continuous)
                    )
            }
            .disabled(isFinishing)
            .buttonStyle(.pressable)
        }
    }

    private func restStatusText(_ monitor: RestRecoveryMonitor) -> String {
        switch monitor.phase {
        case .waitingForSet:
            return "En attente d'un set (s'arme dès \(Int(monitor.armingThresholdBpm.rounded())) bpm)."
        case .inSet(let peak, _):
            return "Set détecté — pic à \(Int(peak.rounded())) bpm. Le repos démarrera dès que le pouls redescend."
        case .recovering(let peak, _, let target, _):
            return "Récupération en cours (pic \(Int(peak.rounded())) bpm) — vibration WHOOP à ≤ \(Int(target.rounded())) bpm"
                + (monitor.mode == .adaptive ? " ou plateau stable." : ".")
        case .ready(_, let bpm, let reason):
            switch reason {
            case .targetReached:
                return "Prêt pour le prochain set ✓ (\(Int(bpm.rounded())) bpm — cible atteinte)."
            case .plateauReached:
                return "Prêt pour le prochain set ✓ (\(Int(bpm.rounded())) bpm — plateau de récupération détecté)."
            }
        }
    }

    private static func formatStartClock(_ date: Date) -> String {
        let cal = Calendar.current
        return String(format: "%02d:%02d", cal.component(.hour, from: date), cal.component(.minute, from: date))
    }

    private static func zoneLabel(_ zone: Int) -> String {
        switch zone {
        case 1: "Zone 1 · Très léger"
        case 2: "Zone 2 · Endurance"
        case 3: "Zone 3 · Aérobie"
        case 4: "Zone 4 · Seuil"
        case 5: "Zone 5 · Maximal"
        default: "Repos / Échauffement"
        }
    }

    private static func zoneColor(_ zone: Int) -> Color {
        switch zone {
        case 1: NoopTheme.textSecondary
        case 2: NoopTheme.Tints.activity.ink
        case 3: NoopTheme.Tints.recoveryHigh.ink
        case 4: NoopTheme.Tints.recoveryMedium.ink
        case 5: NoopTheme.Tints.recoveryLow.ink
        default: NoopTheme.textSecondary
        }
    }
}
