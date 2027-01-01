import NoopCore
import SwiftUI

/// The night that ended on the day: time asleep and its phases, or why there is none.
struct SleepNightCard: View {
    let day: DaySummary
    /// Over the last nights, on the home card only.
    var average: String?

    @Environment(AppState.self) private var appState
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let night = NightSummary(day: day, phone: appState.phoneDay(on: day.date))
        let tint = night == nil ? NoopTheme.Tints.empty : NoopTheme.Tints.sleep
        VStack(alignment: .leading, spacing: NoopTheme.Space.s) {
            CardHeader(title: title, symbol: VitalsMetric.sleep.symbol, tint: tint, font: NoopTheme.Fonts.cardTitle)
                .accessibilityAddTraits(.isHeader)
            if let night {
                content(night)
            } else if day.sleep != nil {
                DetailNote("Aucune nuit analysée pour ce jour.")
            } else {
                noNight
            }
            if let average {
                Hairline()
                CardNote(average)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .noopTintedCard(tint)
    }

    /// With its date when the day above is another one.
    private var title: String {
        day.date == appState.selectedDay.date
            ? String(localized: "La nuit")
            : String(localized: "Nuit du \(NoopTheme.formatShortDate(day.date))")
    }

    @ViewBuilder
    private func content(_ night: NightSummary) -> some View {
        VStack(alignment: .leading, spacing: NoopTheme.Space.xxs) {
            HeroFigure(text: NoopTheme.formatDuration(milli: night.asleepMilli))
            Text("Temps dormi")
                .font(.subheadline)
                .foregroundStyle(NoopTheme.textSecondary)
        }
        .accessibilityElement(children: .combine)
        if case .value(let percent) = VitalsReader.reading(.sleep, in: day) {
            let layout = dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: NoopTheme.Space.xxs))
                : AnyLayout(HStackLayout(spacing: NoopTheme.Space.s))
            layout {
                Text("\(VitalsMetric.sleep.format(percent)) du besoin")
                    .monospacedDigit()
                    .foregroundStyle(NoopTheme.textPrimary)
                StateMark(.sleep(percent: percent))
            }
            .font(.subheadline.weight(.semibold))
        }
        if let stages = day.sleep?.score?.stages, !stages.isEmpty {
            SleepHypnogramChart(stages: stages)
        }
        if !night.phases.isEmpty {
            SegmentBar(segments: (night.phases + [night.awake].compactMap { $0 }).map { ($0.milli, $0.color) })
            boxes(night.phases)
        }
        if let awake = night.awake {
            LegendItem(name: awake.name, value: NoopTheme.formatDuration(milli: awake.milli), color: awake.color)
        }
        if night.noDataMilli >= 60_000 {
            LegendItem(
                name: String(localized: "Sans données"),
                value: NoopTheme.formatDuration(milli: night.noDataMilli),
                color: NoopTheme.textMuted.opacity(0.45)
            )
        }
    }

    /// One box per phase, one under the other at accessibility sizes.
    private func boxes(_ phases: [NightSummary.Phase]) -> some View {
        let isStacked = dynamicTypeSize.isAccessibilitySize
        let layout = isStacked
            ? AnyLayout(VStackLayout(spacing: NoopTheme.Space.xs))
            : AnyLayout(HStackLayout(spacing: NoopTheme.Space.xs))
        return layout {
            ForEach(phases) { phase in
                VStack(alignment: isStacked ? .leading : .center, spacing: 0) {
                    Text(verbatim: NoopTheme.formatDuration(milli: phase.milli))
                        .font(.headline.monospacedDigit())
                        .foregroundStyle(NoopTheme.textPrimary)
                    HStack(spacing: NoopTheme.Space.xxs) {
                        Circle()
                            .fill(phase.color)
                            .frame(width: 8, height: 8)
                        Text(verbatim: phase.name)
                            .font(.footnote)
                            .foregroundStyle(NoopTheme.textSecondary)
                    }
                }
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .frame(maxWidth: .infinity, alignment: isStacked ? .leading : .center)
                .padding(.horizontal, isStacked ? NoopTheme.Space.s : NoopTheme.Space.xxs)
                .padding(.vertical, NoopTheme.Space.xs)
                .background(NoopTheme.background, in: RoundedRectangle(cornerRadius: NoopTheme.Radius.small, style: .continuous))
                .accessibilityElement(children: .combine)
            }
        }
    }

    /// Apple does not say whether reading was refused: only what the settings of Noop know is claimed.
    @ViewBuilder
    private var noNight: some View {
        DetailNote("Pas de données de sommeil")
        if !appState.showsExamples {
            if appState.hasWhoopData {
                // With the strap, a missing night is one not over yet, or one it did not record.
                DetailNote(day.date == LocalDay.today
                    ? "Ta nuit s'affichera après ton réveil, une fois le bracelet synchronisé."
                    : "Le bracelet n'a pas enregistré de nuit ce jour-là.")
            } else if appState.healthKit.isEnabled && appState.healthKit.readsVitals {
                DetailNote("Une montre, l'iPhone ou une autre app doit enregistrer ton sommeil dans Apple Santé.")
            } else {
                NavigationLink("Régler Apple Santé") {
                    HealthKitSettingsView()
                }
                .buttonStyle(.noopSecondary)
            }
        }
    }
}

/// Interactive chronological stepped hypnogram showing Awake, REM, Light, Deep, and No-Data gaps.
/// Touching or dragging scrubs along the night to inspect exact time and sleep stage.
private struct SleepHypnogramChart: View {
    let stages: [WhoopSleepStageSegment]

    @State private var scrubbedUnix: Int64?

    private var startUnix: Int64 { stages.first?.startUnix ?? 0 }
    private var endUnix: Int64 { max(startUnix + 60, stages.last?.endUnix ?? (startUnix + 60)) }

    private var activeReading: SleepHypnogramLookup.Reading? {
        scrubbedUnix.flatMap { SleepHypnogramLookup.reading(at: $0, in: stages) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            header

            HStack(alignment: .top, spacing: 6) {
                VStack(alignment: .leading, spacing: 0) {
                    stageLabel("Éveil", color: NoopTheme.Tints.recoveryLow.ink)
                    Spacer()
                    stageLabel("REM", color: NoopTheme.strainCyan)
                    Spacer()
                    stageLabel("Léger", color: NoopTheme.sleepLavender.opacity(0.65))
                    Spacer()
                    stageLabel("Profond", color: NoopTheme.sleepLavender)
                }
                .frame(width: 48, height: 112)

                GeometryReader { geo in
                    Canvas { context, size in
                        let totalSpan = Double(max(1, endUnix - startUnix))
                        let rowHeight = size.height / 4.0

                        // Subtle horizontal guides
                        for row in 0..<4 {
                            let y = (Double(row) + 0.5) * rowHeight
                            var guide = Path()
                            guide.move(to: CGPoint(x: 0, y: y))
                            guide.addLine(to: CGPoint(x: size.width, y: y))
                            context.stroke(guide, with: .color(.white.opacity(0.06)), lineWidth: 1)
                        }

                        // Highlight off-wrist / noData gaps (> 60 s) visibly
                        for idx in 0..<max(0, stages.count - 1) {
                            let cur = stages[idx]
                            let nxt = stages[idx + 1]
                            if nxt.startUnix - cur.endUnix > 60 {
                                let gx0 = CGFloat(Double(cur.endUnix - startUnix) / totalSpan) * size.width
                                let gx1 = CGFloat(Double(nxt.startUnix - startUnix) / totalSpan) * size.width
                                let gapRect = CGRect(x: gx0, y: 2, width: max(2, gx1 - gx0), height: size.height - 4)
                                context.fill(Path(roundedRect: gapRect, cornerRadius: 3), with: .color(.white.opacity(0.06)))
                            }
                        }

                        // Connectors + horizontal stage blocks (never connect across a > 60 s gap)
                        var prevEndUnix: Int64?
                        var prevEndX: CGFloat?
                        var prevMidY: CGFloat?
                        for seg in stages {
                            let x0 = CGFloat(Double(seg.startUnix - startUnix) / totalSpan) * size.width
                            let x1 = max(x0 + 2, CGFloat(Double(seg.endUnix - startUnix) / totalSpan) * size.width)
                            let row = Self.rowIndex(seg.stage)
                            let midY = CGFloat((Double(row) + 0.5) * rowHeight)
                            let color = Self.color(seg.stage)

                            if let pe = prevEndUnix, seg.startUnix - pe <= 60,
                               let px = prevEndX, let py = prevMidY, abs(py - midY) > 1 {
                                var connector = Path()
                                connector.move(to: CGPoint(x: px, y: py))
                                connector.addLine(to: CGPoint(x: x0, y: midY))
                                context.stroke(connector, with: .color(.white.opacity(0.22)), lineWidth: 1.2)
                            }

                            let barHeight = max(8, rowHeight * 0.52)
                            let rect = CGRect(x: x0, y: midY - barHeight / 2, width: x1 - x0, height: barHeight)
                            let rounded = Path(roundedRect: rect, cornerRadius: 3)
                            context.fill(rounded, with: .color(color))

                            prevEndUnix = seg.endUnix
                            prevEndX = x1
                            prevMidY = midY
                        }

                        // Interactive scrubber cursor
                        if let reading = activeReading {
                            let sx = CGFloat(Double(reading.unix - startUnix) / totalSpan) * size.width
                            var line = Path()
                            line.move(to: CGPoint(x: sx, y: 0))
                            line.addLine(to: CGPoint(x: sx, y: size.height))
                            context.stroke(line, with: .color(.white.opacity(0.8)), lineWidth: 1.5)

                            if let stage = reading.stage {
                                let sy = CGFloat((Double(Self.rowIndex(stage)) + 0.5) * rowHeight)
                                let dot = CGRect(x: sx - 4.5, y: sy - 4.5, width: 9, height: 9)
                                context.fill(Path(ellipseIn: dot), with: .color(Self.color(stage)))
                                context.stroke(Path(ellipseIn: dot), with: .color(.white), lineWidth: 1.5)
                            }
                        }
                    }
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { value in
                                guard geo.size.width > 0 else { return }
                                let frac = Double(value.location.x / geo.size.width)
                                scrubbedUnix = SleepHypnogramLookup.timestamp(atFraction: frac, in: stages)
                            }
                    )
                }
                .frame(height: 112)
            }

            HStack {
                Text(Self.formatClock(startUnix))
                Spacer()
                Text(Self.formatClock((startUnix + endUnix) / 2))
                Spacer()
                Text(Self.formatClock(endUnix))
            }
            .font(.caption2.monospacedDigit())
            .foregroundStyle(NoopTheme.textSecondary)
            .padding(.leading, 54)
        }
        .padding(NoopTheme.Space.s)
        .background(
            NoopTheme.background,
            in: RoundedRectangle(cornerRadius: NoopTheme.Radius.inner, style: .continuous)
        )
        .noopFeedback(.selection, trigger: activeReading?.stage)
    }

    @ViewBuilder
    private var header: some View {
        HStack(spacing: NoopTheme.Space.xs) {
            if let reading = activeReading {
                let stageColor = reading.stage.map(Self.color) ?? NoopTheme.textMuted
                let stageName = reading.stage.map(Self.stageTitle) ?? String(localized: "Sans données")
                let durMin = max(1, Int((Double(reading.durationSeconds) / 60.0).rounded()))
                Circle()
                    .fill(stageColor)
                    .frame(width: 8, height: 8)
                Text(verbatim: "\(Self.formatClock(reading.unix)) · \(stageName) (\(durMin) min)")
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(NoopTheme.textPrimary)
                Spacer(minLength: 0)
                Button {
                    scrubbedUnix = nil
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.caption)
                        .foregroundStyle(NoopTheme.textSecondary)
                }
                .accessibilityLabel("Effacer la sélection")
            } else {
                Text("Cycles de la nuit")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(NoopTheme.textSecondary)
                Spacer(minLength: 0)
                Text("Toucher pour explorer")
                    .font(.caption2)
                    .foregroundStyle(NoopTheme.textMuted)
            }
        }
    }

    private func stageLabel(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(color)
            .lineLimit(1)
    }

    private static func stageTitle(_ stage: WhoopSleepStage) -> String {
        switch stage {
        case .awake: String(localized: "Éveil")
        case .rem: String(localized: "REM")
        case .light: String(localized: "Léger")
        case .deep: String(localized: "Profond")
        }
    }

    private static func rowIndex(_ stage: WhoopSleepStage) -> Int {
        switch stage {
        case .awake: 0
        case .rem: 1
        case .light: 2
        case .deep: 3
        }
    }

    private static func color(_ stage: WhoopSleepStage) -> Color {
        switch stage {
        case .awake: NoopTheme.Tints.recoveryLow.ink
        case .rem: NoopTheme.strainCyan
        case .light: NoopTheme.sleepLavender.opacity(0.55)
        case .deep: NoopTheme.sleepLavender
        }
    }

    private static func formatClock(_ unix: Int64) -> String {
        let date = Date(timeIntervalSince1970: TimeInterval(unix))
        let cal = Calendar.current
        return String(format: "%02d:%02d", cal.component(.hour, from: date), cal.component(.minute, from: date))
    }
}
