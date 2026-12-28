import NoopCore
import SwiftUI

struct StepCalibrationView: View {
    @Environment(AppState.self) private var appState

    private var store: StepCalibrationStore { appState.stepCalibration }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: NoopTheme.Space.m) {
                switch store.phase {
                case .ready:
                    readyContent
                case .running(let startedAt):
                    runningContent(startedAt: startedAt)
                case .result(let session):
                    resultContent(session: session)
                }
            }
            .padding(.horizontal, NoopTheme.Space.screen)
            .padding(.vertical, NoopTheme.Space.m)
        }
        .background(NoopTheme.background.ignoresSafeArea())
        .navigationTitle("Calibration des pas")
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: - 1. État Prêt

    @ViewBuilder
    private var readyContent: some View {
        VStack(alignment: .leading, spacing: NoopTheme.Space.s) {
            Text("Sources actives")
                .font(.footnote.weight(.medium))
                .foregroundStyle(NoopTheme.textSecondary)

            sourcesPills

            Text("Priorité à l'iPhone quand il bouge ; le WHOOP 4.0 prend le relais quand le téléphone est posé.")
                .font(.footnote)
                .foregroundStyle(NoopTheme.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .noopCard()

        VStack(alignment: .leading, spacing: NoopTheme.Space.s) {
            CalibrationKeyValueRow(
                title: String(localized: "Seuil actuel WHOOP"),
                value: StepCalibrationFormat.threshold(store.thresholdG)
            )
            CalibrationKeyValueRow(
                title: String(localized: "Sessions enregistrées"),
                value: "\(store.sessions.count)"
            )
            Text("Mets l'iPhone en poche et le WHOOP au poignet, puis marche 3 à 5 min. Fonctionne écran verrouillé.")
                .font(.footnote)
                .foregroundStyle(NoopTheme.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .noopCard()

        Button {
            appState.startStepCalibration()
        } label: {
            Text("Démarrer une calibration")
        }
        .buttonStyle(.noopPrimary)

        if !store.sessions.isEmpty {
            CalibrationHistoryCard(sessions: store.sessions)
        }
    }

    @ViewBuilder
    private var sourcesPills: some View {
        let whoopPill = whoopSourceStatus
        let phonePill = phoneSourceStatus
        ViewThatFits(in: .horizontal) {
            HStack(spacing: NoopTheme.Space.xs) {
                CalibrationPill(text: whoopPill.label, style: whoopPill.style)
                CalibrationPill(text: phonePill.label, style: phonePill.style)
            }
            VStack(alignment: .leading, spacing: NoopTheme.Space.xs) {
                CalibrationPill(text: whoopPill.label, style: whoopPill.style)
                CalibrationPill(text: phonePill.label, style: phonePill.style)
            }
        }
    }

    private var whoopSourceStatus: (label: String, style: CalibrationPill.Style) {
        if store.isReceiving100Hz() {
            return (String(localized: "● WHOOP 4.0 · 100 Hz"), .ok)
        }
        if appState.strapStatus.state.isOnline {
            return (String(localized: "● WHOOP 4.0 · 100 Hz"), .live)
        }
        return (String(localized: "○ WHOOP 4.0 · hors ligne"), .neutral)
    }

    private var phoneSourceStatus: (label: String, style: CalibrationPill.Style) {
        if StepCounter.isAuthorized {
            return (String(localized: "● Podomètre iPhone"), .ok)
        }
        if StepCounter.isAvailable && !StepCounter.isDenied {
            return (String(localized: "● Podomètre iPhone"), .live)
        }
        return (String(localized: "○ Podomètre iPhone"), .neutral)
    }

    // MARK: - 2. État En cours

    @ViewBuilder
    private func runningContent(startedAt: Date) -> some View {
        CalibrationSurfaceCard(style: .live) {
            VStack(alignment: .leading, spacing: NoopTheme.Space.s) {
                CalibrationPill(text: String(localized: "● Enregistrement actif"), style: .live)

                TimelineView(.periodic(from: startedAt, by: 1.0)) { context in
                    Text(verbatim: StepCalibrationFormat.elapsed(from: startedAt, to: context.date))
                        .font(.system(size: 34, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(NoopTheme.textPrimary)
                }

                Text("Tu peux verrouiller l'iPhone et le mettre en poche. Les paquets 100 Hz sont aussi notés dans Socle.")
                    .font(.footnote)
                    .foregroundStyle(NoopTheme.textSecondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }

        CalibrationSplitTiles(
            left: .init(
                title: String(localized: "iPhone (réf.)"),
                value: StepCalibrationFormat.steps(store.livePhoneSteps),
                subtitle: String(localized: "podomètre"),
                valueColor: NoopTheme.textPrimary
            ),
            right: .init(
                title: "WHOOP 4.0",
                value: StepCalibrationFormat.steps(store.liveStrapSteps),
                subtitle: String(localized: "seuil \(StepCalibrationFormat.threshold(store.activeSessionThresholdG))"),
                valueColor: NoopTheme.fat
            )
        )

        Button {
            Task { await appState.finishStepCalibration() }
        } label: {
            Text("Terminer la session")
        }
        .buttonStyle(.noopDestructive)
        .disabled(store.isFinishing)
    }

    // MARK: - 3. État Résultat

    @ViewBuilder
    private func resultContent(session: StepCalibrationSession) -> some View {
        let hasRecommendation = session.recommendedThresholdG != nil
        CalibrationSurfaceCard(style: hasRecommendation ? .good : .neutral) {
            VStack(alignment: .leading, spacing: NoopTheme.Space.s) {
                Text("Session terminée · \(StepCalibrationFormat.verboseDuration(from: session.startedAt, to: session.endedAt))")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(NoopTheme.textSecondary)

                CalibrationSplitTiles(
                    left: .init(
                        title: "iPhone",
                        value: StepCalibrationFormat.steps(session.phoneSteps),
                        subtitle: nil,
                        valueColor: NoopTheme.textPrimary
                    ),
                    right: .init(
                        title: "WHOOP 4.0",
                        value: StepCalibrationFormat.steps(session.strapSteps),
                        subtitle: nil,
                        valueColor: hasRecommendation ? NoopTheme.recoveryGreen : NoopTheme.textPrimary
                    )
                )

                CalibrationKeyValueRow(
                    title: String(localized: "Écart"),
                    value: StepCalibrationFormat.differenceDetail(session),
                    valueColor: differenceColor(for: session)
                )

                CalibrationKeyValueRow(
                    title: String(localized: "Seuil conseillé"),
                    value: recommendedLabel(for: session)
                )
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }

        if let recommended = session.recommendedThresholdG,
           abs(recommended - store.thresholdG) >= 0.0005 {
            Button {
                appState.applyStepThreshold(recommended)
            } label: {
                Text("Appliquer le seuil \(StepCalibrationFormat.threshold(recommended))")
            }
            .buttonStyle(.noopPrimary)
        }

        Button {
            store.keepCurrentThreshold()
        } label: {
            Text("Garder \(StepCalibrationFormat.threshold(store.thresholdG))")
        }
        .buttonStyle(.noopSecondary)

        CalibrationHistoryCard(sessions: store.sessions)
    }

    private func differenceColor(for session: StepCalibrationSession) -> Color {
        guard let pct = session.percentDifference else { return NoopTheme.textSecondary }
        if abs(pct) <= 5 { return NoopTheme.recoveryGreen }
        if abs(pct) <= 15 { return NoopTheme.amberFill }
        return NoopTheme.textPrimary
    }

    private func recommendedLabel(for session: StepCalibrationSession) -> String {
        if let recommended = session.recommendedThresholdG {
            return StepCalibrationFormat.threshold(recommended)
        }
        if session.phoneSteps < StepCalibration.minimumReferenceSteps {
            return String(localized: "Marche trop courte (< 20 pas)")
        }
        return String(localized: "Signal 100 Hz absent")
    }
}

// MARK: - Subviews

private struct CalibrationPill: View {
    enum Style { case ok, live, neutral }

    let text: String
    let style: Style

    var body: some View {
        Text(verbatim: text)
            .font(.caption.weight(.semibold))
            .foregroundStyle(foreground)
            .padding(.horizontal, NoopTheme.Space.s)
            .padding(.vertical, 6)
            .background(fill, in: Capsule())
            .noopContrastOutline(Capsule())
    }

    private var foreground: Color {
        switch style {
        case .ok: NoopTheme.recoveryGreen
        case .live: NoopTheme.fat
        case .neutral: NoopTheme.textSecondary
        }
    }

    private var fill: Color {
        switch style {
        case .ok: NoopTheme.recoveryGreen.opacity(0.16)
        case .live: NoopTheme.fat.opacity(0.16)
        case .neutral: NoopTheme.cardElevated
        }
    }
}

private struct CalibrationSurfaceCard<Content: View>: View {
    enum Style { case neutral, live, good }

    let style: Style
    @ViewBuilder let content: Content

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: NoopTheme.Radius.card, style: .continuous)
        content
            .padding(NoopTheme.Space.m)
            .background(fill, in: shape)
            .overlay {
                if let borderColor {
                    shape.strokeBorder(borderColor, lineWidth: 1)
                        .allowsHitTesting(false)
                }
            }
            .noopContrastOutline(shape)
    }

    private var fill: Color {
        switch style {
        case .neutral: NoopTheme.card
        case .live: NoopTheme.fat.opacity(0.11)
        case .good: NoopTheme.Tints.recoveryHigh.fill
        }
    }

    private var borderColor: Color? {
        switch style {
        case .neutral: nil
        case .live: NoopTheme.fat.opacity(0.30)
        case .good: NoopTheme.recoveryGreen.opacity(0.30)
        }
    }
}

private struct CalibrationSplitTiles: View {
    struct TileData {
        let title: String
        let value: String
        let subtitle: String?
        let valueColor: Color
    }

    let left: TileData
    let right: TileData

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(spacing: NoopTheme.Space.xs) {
                tile(left)
                tile(right)
            }
        } else {
            HStack(spacing: NoopTheme.Space.xs) {
                tile(left)
                tile(right)
            }
        }
    }

    private func tile(_ item: TileData) -> some View {
        let shape = RoundedRectangle(cornerRadius: NoopTheme.Radius.inner, style: .continuous)
        return VStack(alignment: .leading, spacing: NoopTheme.Space.xxs) {
            Text(verbatim: item.title)
                .font(.footnote)
                .foregroundStyle(NoopTheme.textSecondary)
            Text(verbatim: item.value)
                .font(.title2.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(item.valueColor)
                .contentTransition(.numericText())
            if let subtitle = item.subtitle {
                Text(verbatim: subtitle)
                    .font(.caption)
                    .foregroundStyle(NoopTheme.textSecondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(NoopTheme.Space.s)
        .background(NoopTheme.cardElevated, in: shape)
        .noopContrastOutline(shape)
        .accessibilityElement(children: .combine)
    }
}

private struct CalibrationKeyValueRow: View {
    let title: String
    let value: String
    var valueColor: Color = NoopTheme.textPrimary

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: NoopTheme.Space.xxs))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: NoopTheme.Space.s))
        layout {
            Text(verbatim: title)
                .font(.subheadline)
                .foregroundStyle(NoopTheme.textSecondary)
            if !dynamicTypeSize.isAccessibilitySize {
                Spacer(minLength: 0)
            }
            Text(verbatim: value)
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(valueColor)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct CalibrationHistoryCard: View {
    let sessions: [StepCalibrationSession]

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(alignment: .leading, spacing: NoopTheme.Space.s) {
            Text("Historique des calibrations")
                .font(.footnote.weight(.medium))
                .foregroundStyle(NoopTheme.textSecondary)

            ForEach(Array(sessions.reversed().prefix(10))) { item in
                row(
                    left: StepCalibrationFormat.historyDate(item.endedAt),
                    leftColor: NoopTheme.textPrimary,
                    right: StepCalibrationFormat.historyComparison(item),
                    rightColor: NoopTheme.textPrimary
                )
            }

            if !sessions.isEmpty {
                Hairline()
            }

            row(
                left: String(localized: "Notes envoyées sur Socle"),
                leftColor: NoopTheme.textMuted,
                right: "✓ .nraw",
                rightColor: NoopTheme.recoveryGreen
            )
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .noopCard()
    }

    private func row(left: String, leftColor: Color, right: String, rightColor: Color) -> some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: NoopTheme.Space.xxs))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: NoopTheme.Space.s))
        return layout {
            Text(verbatim: left)
                .font(.footnote)
                .foregroundStyle(leftColor)
            if !dynamicTypeSize.isAccessibilitySize {
                Spacer(minLength: 0)
            }
            Text(verbatim: right)
                .font(.footnote.weight(.medium))
                .monospacedDigit()
                .foregroundStyle(rightColor)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Formatting

private enum StepCalibrationFormat {
    static func threshold(_ value: Double) -> String {
        "\(value.appFormatted(decimals: 3))\u{00A0}g"
    }

    static func steps(_ count: Int) -> String {
        VitalsTile.steps.format(Double(count))
    }

    static func elapsed(from start: Date, to end: Date) -> String {
        let total = max(0, Int(end.timeIntervalSince(start)))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let seconds = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        }
        return String(format: "%02d:%02d", minutes, seconds)
    }

    static func verboseDuration(from start: Date, to end: Date) -> String {
        let total = max(0, Int(end.timeIntervalSince(start).rounded()))
        let minutes = total / 60
        let seconds = total % 60
        if minutes > 0 {
            return String(localized: "\(minutes) min \(seconds) s")
        }
        return String(localized: "\(seconds) s")
    }

    static func differenceDetail(_ session: StepCalibrationSession) -> String {
        let diff = session.stepDifference
        let signedSteps = signedInteger(diff)
        guard let pct = session.percentDifference else {
            return String(localized: "\(signedSteps) pas")
        }
        let signedPct = signedPercent(pct, decimals: 1)
        return String(localized: "\(signedSteps) pas (\(signedPct))")
    }

    static func historyDate(_ date: Date) -> String {
        let dayPart = date.formatted(
            .dateTime.day().month(.abbreviated).locale(AppLocale.current)
        )
        let timePart = date.formatted(
            .dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits).locale(AppLocale.current)
        )
        return "\(dayPart) · \(timePart)"
    }

    static func historyComparison(_ session: StepCalibrationSession) -> String {
        let left = steps(session.phoneSteps)
        let right = steps(session.strapSteps)
        guard let pct = session.percentDifference else {
            return "\(left) vs \(right)"
        }
        return "\(left) vs \(right) (\(signedPercent(pct, decimals: 0)))"
    }

    private static func signedInteger(_ value: Int) -> String {
        if value < 0 { return "−\(abs(value))" }
        if value > 0 { return "+\(value)" }
        return "0"
    }

    private static func signedPercent(_ value: Double, decimals: Int) -> String {
        let threshold = decimals == 0 ? 0.5 : 0.05
        let formatted = abs(value).appFormatted(decimals: decimals)
        if value <= -threshold { return "−\(formatted)\u{00A0}%" }
        if value >= threshold { return "+\(formatted)\u{00A0}%" }
        return "\(0.0.appFormatted(decimals: decimals))\u{00A0}%"
    }
}
