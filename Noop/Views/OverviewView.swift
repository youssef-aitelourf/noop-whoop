import NoopCore
import SwiftUI

struct OverviewView: View {
    @Environment(AppState.self) private var appState
    @State private var showStrapSheet = false

    private var snapshot: DashboardSnapshot { appState.snapshot }
    private var telemetry: CoachTelemetryContext { appState.telemetryContext }
    private var day: DaySummary { appState.selectedDay }
    private var baselines: BaselineMetrics { snapshot.baselines }

    private var quickStripDays: [DaySummary] {
        Array(snapshot.days.suffix(7))
    }

    private var selectedDayIndex: Int? {
        snapshot.days.firstIndex(where: { $0.date == appState.selectedDate })
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    headerSection
                    daySelectorSection
                    heroGaugesSection
                    chargeVigilanceSection
                    healthMonitorSection
                    sleepArchitectureSection
                    activitiesSection
                    coachQuickActionsSection
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 28)
            }
            .background(NoopTheme.background)
            .navigationBarHidden(true)
        }
        .sheet(isPresented: $showStrapSheet) {
            StrapConnectionSheet()
        }
    }

    // MARK: - Header

    private var headerSection: some View {
        HStack(alignment: .center) {
            Text("Aujourd'hui")
                .font(.system(size: 28, weight: .bold))
                .foregroundStyle(NoopTheme.textPrimary)

            Spacer(minLength: 12)

            HStack(spacing: 8) {
                Button {
                    handleDataSourcePillTap()
                } label: {
                    dataSourcePill
                }
                .buttonStyle(.plain)

                Button {
                    showStrapSheet = true
                } label: {
                    Image(systemName: "antenna.radiowaves.left.and.right")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(
                            appState.strapStatus.state.isOnline
                                ? NoopTheme.recoveryGreen
                                : NoopTheme.textSecondary
                        )
                        .frame(width: 32, height: 32)
                        .background(NoopTheme.cardElevated)
                        .overlay(Circle().stroke(NoopTheme.border, lineWidth: 1))
                        .clipShape(Circle())
                        .shadow(
                            color: appState.strapStatus.state.isOnline
                                ? NoopTheme.recoveryGreen.opacity(0.4)
                                : .clear,
                            radius: 6
                        )
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Connexion bracelet WHOOP 4.0")
            }
        }
        .padding(.top, 8)
    }

    private func handleDataSourcePillTap() {
        if appState.strapStatus.state.isOnline || snapshot.mode == .bluetooth {
            showStrapSheet = true
        } else if snapshot.mode == .synthetic {
            appState.selectedTab = .settings
        } else {
            showStrapSheet = true
        }
    }

    private var dataSourcePill: some View {
        let strap = appState.strapStatus
        let label = dataSourcePillLabel(strap: strap)
        let glow = dataSourcePillGlow(strap: strap)

        return Text(label)
            .font(.caption2.weight(.semibold))
            .tracking(0.6)
            .foregroundStyle(NoopTheme.textPrimary)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(NoopTheme.cardElevated)
            .overlay(
                Capsule()
                    .stroke(
                        strap.state.isOnline ? glow.opacity(0.55) : NoopTheme.border,
                        lineWidth: 1
                    )
            )
            .clipShape(Capsule())
            .shadow(color: glow.opacity(strap.state.isOnline ? 0.45 : 0.28), radius: 8, x: 0, y: 0)
    }

    private func dataSourcePillLabel(strap: StrapLiveStatus) -> String {
        if strap.state.isOnline {
            var parts = ["BLE"]
            if let hr = strap.liveHeartRate, hr > 0 {
                parts.append("\(hr) BPM")
            }
            if let batt = strap.batteryPercent {
                parts.append("\(Int(batt.rounded()))%")
            }
            if parts.count == 1 {
                return "WHOOP 4.0 · CONNECTÉ"
            }
            return parts.joined(separator: " · ")
        }
        switch snapshot.mode {
        case .bluetooth:
            return "BLUETOOTH · CONNECTER"
        case .synthetic:
            return "SYNTHÉTIQUE · \(snapshot.scenario.titleFr.uppercased())"
        case .live:
            return appState.whoopConnected ? "API CLOUD · CONNECTÉ" : "API CLOUD"
        }
    }

    private func dataSourcePillGlow(strap: StrapLiveStatus) -> Color {
        if strap.state.isOnline { return NoopTheme.recoveryGreen }
        switch snapshot.mode {
        case .live: return NoopTheme.recoveryGreen
        case .bluetooth: return NoopTheme.strainCyan
        case .synthetic: return NoopTheme.strainCyan
        }
    }

    // MARK: - Charge & Vigilance

    private var chargeVigilanceSection: some View {
        let ctx = telemetry
        return VStack(alignment: .leading, spacing: 12) {
            sectionTitle("Charge & Vigilance (Sciences du sport)")
            HStack(spacing: 10) {
                acwrMetricTile(ctx.acwr)
                hrvCVMetricTile(ctx.hrvCV7dPct)
                vigilanceMetricTile(ctx)
            }
        }
    }

    private func acwrMetricTile(_ acwr: Double) -> some View {
        let (label, color) = acwrZone(acwr)
        return telemetryTile(
            title: "ACWR",
            value: String(format: "%.2f", acwr),
            hint: label,
            hintColor: color
        )
    }

    private func acwrZone(_ acwr: Double) -> (String, Color) {
        if acwr > 1.5 {
            ("Surcharge", NoopTheme.recoveryRed)
        } else if (0.8 ... 1.3).contains(acwr) {
            ("Optimal", NoopTheme.recoveryGreen)
        } else {
            ("Sous-charge", NoopTheme.recoveryYellow)
        }
    }

    private func hrvCVMetricTile(_ cvPct: Double?) -> some View {
        let value = cvPct.map { String(format: "%.1f%%", $0) } ?? "—"
        let stable = (cvPct ?? 10) < 8.0
        let hint = stable ? "Stable" : "Instable"
        let color = stable ? NoopTheme.recoveryGreen : NoopTheme.recoveryYellow
        return telemetryTile(title: "VFC CV 7j", value: value, hint: hint, hintColor: color)
    }

    private func vigilanceMetricTile(_ ctx: CoachTelemetryContext) -> some View {
        let level = ctx.illnessRiskLevel
        let color = illnessRiskColor(level)
        let triggerHint = ctx.illnessTriggers.isEmpty
            ? "—"
            : "\(ctx.illnessTriggers.count) signal\(ctx.illnessTriggers.count > 1 ? "aux" : "")"
        return telemetryTile(
            title: "Vigilance",
            value: level.labelFr,
            hint: triggerHint,
            hintColor: color,
            valueColor: color
        )
    }

    private func illnessRiskColor(_ level: IllnessRiskLevel) -> Color {
        switch level {
        case .low: NoopTheme.recoveryGreen
        case .moderate: NoopTheme.recoveryYellow
        case .elevated: NoopTheme.recoveryRed
        }
    }

    private func telemetryTile(
        title: String,
        value: String,
        hint: String,
        hintColor: Color,
        valueColor: Color = NoopTheme.textPrimary
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(NoopTheme.textMuted)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
            Text(value)
                .font(.subheadline.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(valueColor)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(hint)
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(hintColor)
                .lineLimit(2)
                .minimumScaleFactor(0.85)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .noopCard(padding: 10)
    }

    // MARK: - Day Selector

    private var daySelectorSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                dayStepButton(direction: -1)
                Spacer()
                Text(NoopTheme.formatFullDateFr(appState.selectedDate))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(NoopTheme.textPrimary)
                Spacer()
                dayStepButton(direction: 1)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(quickStripDays) { stripDay in
                        dayPill(for: stripDay)
                    }
                }
            }
        }
    }

    private func dayStepButton(direction: Int) -> some View {
        Button {
            guard let idx = selectedDayIndex else { return }
            let next = idx + direction
            guard snapshot.days.indices.contains(next) else { return }
            appState.selectDate(snapshot.days[next].date)
        } label: {
            Image(systemName: direction < 0 ? "chevron.left" : "chevron.right")
                .font(.body.weight(.semibold))
                .foregroundStyle(NoopTheme.textSecondary)
                .frame(width: 36, height: 36)
                .background(NoopTheme.card)
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(NoopTheme.border, lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .disabled({
            guard let idx = selectedDayIndex else { return true }
            let next = idx + direction
            return !snapshot.days.indices.contains(next)
        }())
    }

    private func dayPill(for stripDay: DaySummary) -> some View {
        let isSelected = stripDay.date == appState.selectedDate
        let dayNumber = dayNumber(from: stripDay.date)
        let weekday = NoopTheme.formatWeekdayShort(stripDay.date)

        return Button {
            appState.selectDate(stripDay.date)
        } label: {
            VStack(spacing: 6) {
                Text(weekday.uppercased())
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(isSelected ? NoopTheme.textPrimary : NoopTheme.textMuted)
                Text(dayNumber)
                    .font(.subheadline.weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(NoopTheme.textPrimary)
                Circle()
                    .fill(recoveryDotColor(for: stripDay.recoveryZone))
                    .frame(width: 6, height: 6)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(isSelected ? NoopTheme.cardElevated : NoopTheme.card)
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(isSelected ? NoopTheme.strainCyan.opacity(0.5) : NoopTheme.border, lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
    }

    private func dayNumber(from isoDate: String) -> String {
        let parts = isoDate.split(separator: "-")
        guard parts.count == 3, let d = Int(parts[2]) else { return "—" }
        return "\(d)"
    }

    private func recoveryDotColor(for zone: RecoveryZone) -> Color {
        switch zone {
        case .green: NoopTheme.recoveryGreen
        case .yellow: NoopTheme.recoveryYellow
        case .red: NoopTheme.recoveryRed
        }
    }

    // MARK: - Hero Gauges

    private var heroGaugesSection: some View {
        VStack(spacing: 16) {
            recoveryHero

            HStack(alignment: .top, spacing: 12) {
                strainGauge
                sleepGauge
            }
        }
    }

    private var recoveryScore: Double {
        day.recovery?.score?.recoveryScore ?? 0
    }

    private var recoveryHero: some View {
        VStack(spacing: 12) {
            RadialGaugeView(
                value: recoveryScore,
                max: 100,
                displayValue: recoveryScore > 0 ? "\(Int(recoveryScore.rounded()))%" : "—",
                label: "Récupération",
                sublabel: day.recovery?.score?.userCalibrating == true ? "Calibration" : day.recoveryZone.labelFr,
                color: NoopTheme.recoveryColor(for: recoveryScore),
                size: 176,
                lineWidth: 14
            )

            HStack(spacing: 10) {
                deltaChip(
                    title: "VFC",
                    value: hrvValue,
                    unit: "ms",
                    delta: hrvDelta,
                    invertDeltaColor: false
                )
                deltaChip(
                    title: "FC repos",
                    value: rhrValue,
                    unit: "bpm",
                    delta: rhrDelta,
                    invertDeltaColor: true
                )
            }
        }
        .frame(maxWidth: .infinity)
        .noopCard(padding: 16)
    }

    private var hrvValue: String {
        guard let hrv = day.recovery?.score?.hrvRmssdMilli, hrv > 0 else { return "—" }
        return String(format: "%.0f", hrv)
    }

    private var rhrValue: String {
        guard let rhr = day.recovery?.score?.restingHeartRate, rhr > 0 else { return "—" }
        return String(format: "%.0f", rhr)
    }

    private var hrvDelta: Double? {
        guard let hrv = day.recovery?.score?.hrvRmssdMilli, hrv > 0 else { return nil }
        return hrv - baselines.avgHrv
    }

    private var rhrDelta: Double? {
        guard let rhr = day.recovery?.score?.restingHeartRate, rhr > 0 else { return nil }
        return rhr - baselines.avgRhr
    }

    private func deltaChip(title: String, value: String, unit: String, delta: Double?, invertDeltaColor: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption2.weight(.medium))
                .foregroundStyle(NoopTheme.textMuted)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(value)
                    .font(.headline.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(NoopTheme.textPrimary)
                Text(unit)
                    .font(.caption2)
                    .foregroundStyle(NoopTheme.textSecondary)
            }
            if let delta {
                Text(formattedDelta(delta, unit: unit == "ms" ? " ms" : " bpm", invert: invertDeltaColor))
                    .font(.caption2.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(deltaColor(delta, invert: invertDeltaColor))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(NoopTheme.background.opacity(0.6))
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }

    private func formattedDelta(_ delta: Double, unit: String, invert: Bool) -> String {
        let sign = delta >= 0 ? "+" : ""
        return "\(sign)\(String(format: "%.1f", delta))\(unit) vs base"
    }

    private func deltaColor(_ delta: Double, invert: Bool) -> Color {
        let positive = invert ? delta < 0 : delta > 0
        let negative = invert ? delta > 0 : delta < 0
        if abs(delta) < 0.05 { return NoopTheme.textSecondary }
        if positive { return NoopTheme.recoveryGreen }
        if negative { return NoopTheme.recoveryRed }
        return NoopTheme.textSecondary
    }

    private var strainValue: Double {
        day.cycle?.score?.strain ?? 0
    }

    private var strainGauge: some View {
        let target = day.strainTarget
        let sublabel = String(
            format: "Cible %.1f–%.1f",
            target.min,
            target.max
        )
        let kcal = day.caloriesBurned

        return VStack(spacing: 8) {
            RadialGaugeView(
                value: strainValue,
                max: 21,
                displayValue: strainValue > 0 ? String(format: "%.1f", strainValue) : "—",
                label: "Strain",
                sublabel: sublabel,
                color: NoopTheme.strainCyan,
                size: 138,
                lineWidth: 11,
                targetRange: target.min ... target.max
            )
            Text("\(kcal) kcal")
                .font(.caption.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(NoopTheme.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .noopCard(padding: 12)
    }

    private var sleepPerformance: Double {
        day.sleep?.score?.sleepPerformancePercentage ?? 0
    }

    private var sleepGauge: some View {
        let actual = NoopTheme.formatDuration(milli: day.sleepDurationMilli)
        let needed = NoopTheme.formatDuration(milli: day.sleepNeededMilli)
        let efficiency = day.sleep?.score?.sleepEfficiencyPercentage

        return VStack(spacing: 8) {
            RadialGaugeView(
                value: sleepPerformance,
                max: 100,
                displayValue: sleepPerformance > 0 ? "\(Int(sleepPerformance.rounded()))%" : "—",
                label: "Sommeil",
                sublabel: "\(actual) / \(needed)",
                color: NoopTheme.sleepLavender,
                size: 138,
                lineWidth: 11
            )
            if let efficiency, efficiency > 0 {
                Text(String(format: "%.0f %% efficacité", efficiency))
                    .font(.caption.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(NoopTheme.textSecondary)
            }
        }
        .frame(maxWidth: .infinity)
        .noopCard(padding: 12)
    }

    // MARK: - Health Monitor

    private var healthMonitorSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle("Capteurs WHOOP 4.0")
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                ForEach(Array(snapshot.healthMonitor.enumerated()), id: \.element.id) { index, metric in
                    healthMetricCard(metric)
                        .if(index == snapshot.healthMonitor.count - 1 && snapshot.healthMonitor.count == 5) { view in
                            view.gridCellColumns(2)
                        }
                }
            }
        }
    }

    private func healthMetricCard(_ metric: HealthMonitorMetric) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(metric.shortLabel)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(NoopTheme.textMuted)

            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(String(format: valueFormat(for: metric), metric.value))
                    .font(.title3.weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(NoopTheme.textPrimary)
                Text(metric.unit)
                    .font(.caption2)
                    .foregroundStyle(NoopTheme.textSecondary)
            }

            Text(deltaLabel(for: metric))
                .font(.caption2.weight(.medium))
                .monospacedDigit()
                .foregroundStyle(NoopTheme.textSecondary)

            healthRangeBar(metric)

            Text(metric.status.labelFr)
                .font(.caption2.weight(.bold))
                .foregroundStyle(NoopTheme.healthStatusColor(for: metric.status))
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(NoopTheme.healthStatusColor(for: metric.status).opacity(0.12))
                .clipShape(Capsule())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .noopCard(padding: 12)
    }

    private func valueFormat(for metric: HealthMonitorMetric) -> String {
        switch metric.kind {
        case .hrv, .rhr:
            "%.0f"
        case .respiratoryRate, .skinTemp:
            "%.1f"
        case .spo2:
            "%.0f"
        }
    }

    private func deltaLabel(for metric: HealthMonitorMetric) -> String {
        let sign = metric.delta >= 0 ? "+" : ""
        return "\(sign)\(String(format: "%.1f", metric.delta)) \(metric.unit) vs base"
    }

    private func healthRangeBar(_ metric: HealthMonitorMetric) -> some View {
        let span = metric.maxNormal - metric.minNormal
        let padding = max(span * 0.35, 0.5)
        let barMin = metric.minNormal - padding
        let barMax = metric.maxNormal + padding
        let range = barMax - barMin
        let marker = range > 0 ? (metric.value - barMin) / range : 0.5
        let normStart = range > 0 ? (metric.minNormal - barMin) / range : 0.25
        let normEnd = range > 0 ? (metric.maxNormal - barMin) / range : 0.75

        return GeometryReader { geo in
            let w = geo.size.width
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(NoopTheme.border.opacity(0.6))
                    .frame(height: 6)
                Capsule()
                    .fill(NoopTheme.recoveryGreen.opacity(0.35))
                    .frame(width: max(0, (normEnd - normStart) * w), height: 6)
                    .offset(x: normStart * w)
                Circle()
                    .fill(NoopTheme.healthStatusColor(for: metric.status))
                    .frame(width: 10, height: 10)
                    .offset(x: min(max(marker * w - 5, 0), w - 10))
            }
        }
        .frame(height: 10)
    }

    // MARK: - Sleep Architecture

    private var sleepArchitectureSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle("Architecture du sommeil & besoin")
            if let score = day.sleep?.score {
                sleepStageBlock(score.stageSummary)
                sleepNeededBlock(score.sleepNeeded)
            } else {
                emptyCard("Aucune nuit principale enregistrée pour ce jour.")
            }
        }
    }

    private func sleepStageBlock(_ stages: WhoopSleepStageSummary) -> some View {
        let segments: [(String, Int, Color)] = [
            ("Éveillé", stages.totalAwakeTimeMilli, NoopTheme.textMuted),
            ("Léger", stages.totalLightSleepTimeMilli, NoopTheme.sleepLavender.opacity(0.45)),
            ("Profond SWS", stages.totalSlowWaveSleepTimeMilli, NoopTheme.sleepLavender.opacity(0.85)),
            ("Paradoxal REM", stages.totalRemSleepTimeMilli, NoopTheme.strainCyan.opacity(0.7)),
        ]
        let total = max(segments.reduce(0) { $0 + $1.1 }, 1)

        return VStack(alignment: .leading, spacing: 12) {
            GeometryReader { geo in
                HStack(spacing: 2) {
                    ForEach(Array(segments.enumerated()), id: \.offset) { _, item in
                        let fraction = CGFloat(item.1) / CGFloat(total)
                        if fraction > 0 {
                            RoundedRectangle(cornerRadius: 4)
                                .fill(item.2)
                                .frame(width: max(2, fraction * geo.size.width))
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .clipShape(RoundedRectangle(cornerRadius: 8))
            }
            .frame(height: 14)

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: 8) {
                ForEach(Array(segments.enumerated()), id: \.offset) { _, item in
                    HStack(spacing: 6) {
                        Circle().fill(item.2).frame(width: 8, height: 8)
                        Text(item.0)
                            .font(.caption2)
                            .foregroundStyle(NoopTheme.textSecondary)
                        Spacer(minLength: 0)
                        Text(NoopTheme.formatDuration(milli: item.1))
                            .font(.caption2.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(NoopTheme.textPrimary)
                    }
                }
            }

            HStack {
                Label("\(stages.disturbanceCount) perturbations", systemImage: "waveform.path.ecg")
                Spacer()
                Label("\(stages.sleepCycleCount) cycles", systemImage: "arrow.triangle.2.circlepath")
            }
            .font(.caption2.weight(.medium))
            .foregroundStyle(NoopTheme.textMuted)
        }
        .noopCard(padding: 16)
    }

    private func sleepNeededBlock(_ needed: WhoopSleepNeeded) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            sleepNeedRow("Base", needed.baselineMilli)
            sleepNeedRow("Dette de sommeil", needed.needFromSleepDebtMilli)
            sleepNeedRow("Strain récent", needed.needFromRecentStrainMilli)
            sleepNeedRow("Sieste", needed.needFromRecentNapMilli)
            Divider().overlay(NoopTheme.border)
            HStack {
                Text("Besoin total")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(NoopTheme.textPrimary)
                Spacer()
                Text(NoopTheme.formatDuration(milli: needed.totalNeededMilli))
                    .font(.subheadline.weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(NoopTheme.sleepLavender)
            }
        }
        .noopCard(padding: 16)
    }

    private func sleepNeedRow(_ title: String, _ milli: Int) -> some View {
        HStack {
            Text(title)
                .font(.caption)
                .foregroundStyle(NoopTheme.textSecondary)
            Spacer()
            Text(NoopTheme.formatDuration(milli: milli))
                .font(.caption.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(NoopTheme.textPrimary)
        }
    }

    // MARK: - Activities

    private var activitiesSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle("Activités & zones FC")
            if day.workouts.isEmpty {
                emptyCard("Journée de récupération — aucune séance enregistrée.")
            } else {
                ForEach(day.workouts) { workout in
                    workoutCard(workout)
                }
            }
        }
    }

    private func workoutCard(_ workout: WhoopWorkout) -> some View {
        let meta = WhoopSports.meta(for: workout.sportId, fallbackName: workout.sportName)
        let score = workout.score

        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Image(systemName: meta.sfSymbol)
                    .font(.title3)
                    .foregroundStyle(NoopTheme.strainCyan)
                    .frame(width: 36, height: 36)
                    .background(NoopTheme.strainCyan.opacity(0.12))
                    .clipShape(RoundedRectangle(cornerRadius: 10))

                VStack(alignment: .leading, spacing: 2) {
                    Text(meta.nameFr)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(NoopTheme.textPrimary)
                    if let score {
                        strainPill(score.strain)
                    }
                }
                Spacer(minLength: 0)
            }

            if let score {
                HStack(spacing: 16) {
                    workoutStat("FC moy.", "\(score.averageHeartRate)", "bpm")
                    workoutStat("FC max", "\(score.maxHeartRate)", "bpm")
                    workoutStat("Énergie", "\(Int(score.kilojoules / 4.184))", "kcal")
                }

                zoneBar(durations: score.zoneDurations)
                zoneLegend(durations: score.zoneDurations)
            } else {
                Text("Score en attente")
                    .font(.caption)
                    .foregroundStyle(NoopTheme.textMuted)
            }
        }
        .noopCard(padding: 16)
    }

    private func strainPill(_ strain: Double) -> some View {
        Text(String(format: "Strain %.1f", strain))
            .font(.caption2.weight(.bold))
            .monospacedDigit()
            .foregroundStyle(NoopTheme.strainCyan)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(NoopTheme.strainCyan.opacity(0.12))
            .clipShape(Capsule())
    }

    private func workoutStat(_ title: String, _ value: String, _ unit: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(NoopTheme.textMuted)
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(value)
                    .font(.caption.weight(.bold))
                    .monospacedDigit()
                Text(unit)
                    .font(.caption2)
                    .foregroundStyle(NoopTheme.textSecondary)
            }
            .foregroundStyle(NoopTheme.textPrimary)
        }
    }

    private func zoneBar(durations: WhoopZoneDurations) -> some View {
        let zones = [
            durations.zoneZeroMilli,
            durations.zoneOneMilli,
            durations.zoneTwoMilli,
            durations.zoneThreeMilli,
            durations.zoneFourMilli,
            durations.zoneFiveMilli,
        ]
        let total = max(durations.totalMilli, 1)
        let colors = zoneColors

        return GeometryReader { geo in
            HStack(spacing: 1) {
                ForEach(Array(zones.enumerated()), id: \.offset) { index, ms in
                    let fraction = CGFloat(ms) / CGFloat(total)
                    if fraction > 0 {
                        Rectangle()
                            .fill(colors[index])
                            .frame(width: max(2, fraction * geo.size.width))
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 6))
        }
        .frame(height: 10)
    }

    private var zoneColors: [Color] {
        [
            Color(red: 0.55, green: 0.58, blue: 0.62),
            Color(red: 0.25, green: 0.55, blue: 0.95),
            Color(red: 0.20, green: 0.75, blue: 0.45),
            Color(red: 0.95, green: 0.78, blue: 0.20),
            Color(red: 0.98, green: 0.45, blue: 0.18),
            Color(red: 0.95, green: 0.22, blue: 0.28),
        ]
    }

    private func zoneLegend(durations: WhoopZoneDurations) -> some View {
        let zones = [
            ("Z0", durations.zoneZeroMilli),
            ("Z1", durations.zoneOneMilli),
            ("Z2", durations.zoneTwoMilli),
            ("Z3", durations.zoneThreeMilli),
            ("Z4", durations.zoneFourMilli),
            ("Z5", durations.zoneFiveMilli),
        ]
        return HStack(spacing: 8) {
            ForEach(Array(zones.enumerated()), id: \.offset) { index, pair in
                HStack(spacing: 4) {
                    Circle()
                        .fill(zoneColors[index])
                        .frame(width: 6, height: 6)
                    Text(pair.0)
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(NoopTheme.textMuted)
                }
            }
        }
    }

    // MARK: - Coach Quick Actions

    private var coachQuickActionsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle("Coach IA")
            VStack(spacing: 0) {
                coachRow("Analyse complète de ma récupération aujourd'hui")
                dividerInset
                coachRow("Quel strain et quelle séance viser aujourd'hui ?")
                dividerInset
                coachRow("Comment optimiser mon sommeil ce soir ?")
            }
            .noopCard(padding: 0)

            Button {
                appState.selectedTab = .journal
            } label: {
                Text("Remplir le Journal du jour")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .foregroundStyle(NoopTheme.background)
                    .background(NoopTheme.recoveryGreen)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
            }
            .buttonStyle(.plain)
        }
    }

    private func coachRow(_ prompt: String) -> some View {
        Button {
            appState.askCoachFromOverview(prompt)
        } label: {
            HStack {
                Text(prompt)
                    .font(.subheadline)
                    .foregroundStyle(NoopTheme.textPrimary)
                    .multilineTextAlignment(.leading)
                Spacer()
                Image(systemName: "sparkles")
                    .font(.body)
                    .foregroundStyle(NoopTheme.sleepLavender)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
        }
        .buttonStyle(.plain)
    }

    private var dividerInset: some View {
        Rectangle()
            .fill(NoopTheme.border)
            .frame(height: 1)
            .padding(.leading, 16)
    }

    // MARK: - Shared UI

    private func sectionTitle(_ text: String) -> some View {
        Text(text)
            .font(.headline.weight(.semibold))
            .foregroundStyle(NoopTheme.textPrimary)
    }

    private func emptyCard(_ message: String) -> some View {
        Text(message)
            .font(.subheadline)
            .foregroundStyle(NoopTheme.textSecondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .noopCard(padding: 16)
    }
}

// MARK: - Conditional modifier

private extension View {
    @ViewBuilder
    func `if`<Content: View>(_ condition: Bool, transform: (Self) -> Content) -> some View {
        if condition {
            transform(self)
        } else {
            self
        }
    }
}

#Preview {
    OverviewView()
        .environment(AppState())
}