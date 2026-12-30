import NoopCore
import SwiftUI

/// Reusable multi-window (`1 h / 6 h / 24 h / 7 d`) interactive detail chart for SQLite-backed
/// strap vitals (HRV, Skin Temp, Respiratory Rate). Touching or dragging shows exact date/time + value.
struct BiometricDetailRangeSection: View {
    enum MetricKind {
        case hrv
        case skinTemp
        case respiratory

        var title: String {
            switch self {
            case .hrv: String(localized: "Évolution détaillée (VFC)")
            case .skinTemp: String(localized: "Évolution détaillée (Température)")
            case .respiratory: String(localized: "Évolution détaillée (Respiration)")
            }
        }

        var unit: String {
            switch self {
            case .hrv: "ms"
            case .skinTemp: "°C"
            case .respiratory: "rpm"
            }
        }

        var color: Color {
            switch self {
            case .hrv: NoopTheme.recoveryGreen
            case .skinTemp: NoopTheme.recoveryYellow
            case .respiratory: NoopTheme.strainCyan
            }
        }

        func formatValue(_ value: Double) -> String {
            switch self {
            case .hrv: "\(Int(value.rounded())) ms"
            case .skinTemp: String(format: "%.2f °C", value)
            case .respiratory: String(format: "%.1f rpm", value)
            }
        }
    }

    let kind: MetricKind

    @State private var window: BiometricRangeWindow = .hours24
    @State private var points: [BiometricTimePoint] = []
    @State private var windowStart: Int64 = 0
    @State private var windowEnd: Int64 = 0
    @State private var selectedPoint: BiometricTimePoint?

    var body: some View {
        DetailSection(title: LocalizedStringKey(kind.title)) {
            VStack(alignment: .leading, spacing: NoopTheme.Space.s) {
                Picker("Durée", selection: $window) {
                    ForEach(BiometricRangeWindow.allCases) { item in
                        Text(verbatim: item.shortLabel).tag(item)
                    }
                }
                .pickerStyle(.segmented)

                readout

                if points.isEmpty {
                    Text("Aucune mesure continue sur cette durée.")
                        .font(.footnote)
                        .foregroundStyle(NoopTheme.textSecondary)
                        .padding(.vertical, NoopTheme.Space.s)
                } else {
                    BiometricInteractiveLineChart(
                        points: points,
                        windowStart: windowStart,
                        windowEnd: windowEnd,
                        maxLineGapSeconds: max(window.maxLineGapSeconds, 3_600),
                        color: kind.color,
                        unit: kind.unit,
                        selectedPoint: $selectedPoint
                    )
                    .frame(height: 164)

                    HStack {
                        Text(Self.formatAxis(windowStart, isMultiDay: window == .days7))
                        Spacer()
                        Text(Self.formatAxis((windowStart + windowEnd) / 2, isMultiDay: window == .days7))
                        Spacer()
                        Text(Self.formatAxis(windowEnd, isMultiDay: window == .days7))
                    }
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(NoopTheme.textSecondary)
                }
            }
        }
        .task(id: window) {
            await loadSeries()
        }
    }

    private var readout: some View {
        HStack(alignment: .firstTextBaseline, spacing: NoopTheme.Space.xs) {
            if let sel = selectedPoint {
                let mode = sel.isInstantaneous ? String(localized: "Instantané") : String(localized: "Moyenne")
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: "\(Self.formatDateTime(sel.timestamp, includeDate: window == .days7)) · \(mode)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(NoopTheme.textSecondary)
                    Text(verbatim: kind.formatValue(sel.value))
                        .font(.headline.monospacedDigit())
                        .foregroundStyle(NoopTheme.textPrimary)
                }
                Spacer(minLength: 0)
                Button {
                    selectedPoint = nil
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(NoopTheme.textSecondary)
                }
                .accessibilityLabel("Effacer la sélection")
            } else {
                Text(window.isInstantaneous
                    ? "Valeurs fines · toucher un point pour lire date et valeur"
                    : "Moyennes par intervalle · toucher un point pour lire date et valeur")
                    .font(.caption)
                    .foregroundStyle(NoopTheme.textSecondary)
            }
        }
    }

    private func loadSeries() async {
        selectedPoint = nil
        let selectedWindow = window
        let selectedKind = kind
        let now = Date()
        let end = Int64(now.timeIntervalSince1970)
        let start = end - selectedWindow.durationSeconds

        let loaded: [BiometricTimePoint] = await Task.detached(priority: .userInitiated) {
            let samples = NoopSQLiteStore.shared.fetchSamples(from: start, to: end)
            switch selectedKind {
            case .hrv:
                return BiometricTimeSeries.hrvRmssd(from: samples, window: selectedWindow, now: now)
            case .skinTemp:
                let allRecent = NoopSQLiteStore.shared.fetchSamples(daysBack: 14, referenceDate: now)
                let anchor = Whoop4SkinTempEstimator.deviceAnchorRaw(from: allRecent)
                    ?? Whoop4SkinTempEstimator.defaultAnchorRaw
                return Whoop4SkinTempEstimator.series(from: samples, anchorRaw: anchor, window: selectedWindow, now: now)
            case .respiratory:
                return RespiratoryRateEstimator.series(from: samples, window: selectedWindow, now: now)
            }
        }.value

        windowStart = start
        windowEnd = end
        points = loaded
    }

    private static func formatDateTime(_ unix: Int64, includeDate: Bool) -> String {
        let d = Date(timeIntervalSince1970: TimeInterval(unix))
        return d.formatted(
            Date.FormatStyle(date: includeDate ? .abbreviated : .omitted, time: .shortened)
                .locale(AppLocale.current)
        )
    }

    private static func formatAxis(_ unix: Int64, isMultiDay: Bool) -> String {
        let d = Date(timeIntervalSince1970: TimeInterval(unix))
        return isMultiDay
            ? d.formatted(.dateTime.weekday(.abbreviated).day().locale(AppLocale.current))
            : d.formatted(.dateTime.hour().minute().locale(AppLocale.current))
    }
}
