import NoopCore
import SwiftUI
import WidgetKit

/// Recovery, Strain and Sleep from the app's last calculation. A missing figure is shown as "—".
struct VitalsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "NoopVitals", provider: VitalsProvider()) { entry in
            VitalsWidgetView(entry: entry)
                .containerBackground(for: .widget) { Color(red: 0.08, green: 0.09, blue: 0.12) }
                .widgetURL(URL(string: "noop://home"))
        }
        .configurationDisplayName("Vigie")
        .description("Recovery, Strain et Sommeil du jour.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular])
    }
}

struct VitalsEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot?
}

struct VitalsProvider: TimelineProvider {
    func placeholder(in context: Context) -> VitalsEntry {
        VitalsEntry(date: Date(), snapshot: nil)
    }

    func getSnapshot(in context: Context, completion: @escaping (VitalsEntry) -> Void) {
        completion(VitalsEntry(date: Date(), snapshot: Self.load()))
    }

    /// The app reloads the widgets when its figures change; the entries only turn the time orange and empty
    /// the figures of a day that is over.
    func getTimeline(in context: Context, completion: @escaping (Timeline<VitalsEntry>) -> Void) {
        let snapshot = Self.load()
        let entries = WidgetSnapshot.entryDates(for: snapshot, now: Date()).map { VitalsEntry(date: $0, snapshot: snapshot) }
        completion(Timeline(entries: entries, policy: .never))
    }

    static func load() -> WidgetSnapshot? {
        UserDefaults(suiteName: WidgetSnapshot.appGroup).flatMap(WidgetSnapshot.load(from:))
    }
}

private enum Ink {
    static let recovery = Color(red: 0.24, green: 0.81, blue: 0.56)
    static let strain = Color(red: 0.36, green: 0.60, blue: 1.0)
    static let sleep = Color(red: 0.76, green: 0.70, blue: 1.0)
    static let stale = Color(red: 0.96, green: 0.67, blue: 0.34)
    static let track = Color.white.opacity(0.14)
    static let muted = Color.white.opacity(0.6)
}

struct VitalsWidgetView: View {
    let entry: VitalsEntry

    @Environment(\.widgetFamily) private var family

    private var snapshot: WidgetSnapshot? { entry.snapshot?.shown(at: entry.date) }
    private var recovery: String { snapshot?.recovery.map { "\($0)" } ?? "—" }
    private var strain: String {
        snapshot?.strain.map { $0.formatted(.number.precision(.fractionLength(1))) } ?? "—"
    }
    private var sleep: String { snapshot?.sleepPercent.map { "\($0)" } ?? "—" }

    var body: some View {
        switch family {
        case .systemSmall: small
        case .accessoryCircular: circular
        case .accessoryRectangular: rectangular
        default: medium
        }
    }

    private var small: some View {
        VStack(spacing: 8) {
            ring(recovery, fraction: snapshot?.recovery.map { Double($0) / 100 }, ink: Ink.recovery, side: 66, line: 6, font: 16)
            HStack(spacing: 14) {
                ring(strain, fraction: snapshot?.strain.map { $0 / 21 }, ink: Ink.strain, side: 38, line: 4, font: 11)
                ring(sleep, fraction: snapshot?.sleepPercent.map { Double($0) / 100 }, ink: Ink.sleep, side: 38, line: 4, font: 11)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
    }

    private var medium: some View {
        VStack(spacing: 10) {
            HStack {
                labelled("Recovery", ring(recovery, fraction: snapshot?.recovery.map { Double($0) / 100 }, ink: Ink.recovery))
                Spacer(minLength: 0)
                labelled("Strain", ring(strain, fraction: snapshot?.strain.map { $0 / 21 }, ink: Ink.strain))
                Spacer(minLength: 0)
                labelled("Sommeil", ring(sleep, fraction: snapshot?.sleepPercent.map { Double($0) / 100 }, ink: Ink.sleep))
            }
            HStack {
                Text(verbatim: "🔋 \(snapshot?.battery.map { "\($0) %" } ?? "—")")
                Spacer(minLength: 0)
                updated
            }
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(Ink.muted)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
    }

    @ViewBuilder
    private var circular: some View {
        // No gauge at zero for a recovery not known yet.
        if let value = snapshot?.recovery {
            Gauge(value: Double(value), in: 0...100) {
                Text(verbatim: "REC")
            } currentValueLabel: {
                Text(verbatim: recovery)
            }
            .gaugeStyle(.accessoryCircular)
            .accessibilityLabel(Text(verbatim: "Recovery \(recovery)"))
        } else {
            ZStack {
                AccessoryWidgetBackground()
                Text(verbatim: "—").font(.title3.weight(.bold))
            }
            .accessibilityLabel(Text(verbatim: "Recovery —"))
        }
    }

    private var rectangular: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: "Recovery \(snapshot?.recovery.map { "\($0) %" } ?? "—")").font(.headline)
            Text(verbatim: "Strain \(strain) · Sommeil \(snapshot?.sleepPercent.map { "\($0) %" } ?? "—")")
                .font(.caption)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var updated: some View {
        if let snapshot {
            let isStale = snapshot.isStale(now: entry.date)
            let time = snapshot.updatedAt.formatted(date: .omitted, time: .shortened)
            let text = Calendar.current.isDate(snapshot.updatedAt, inSameDayAs: entry.date)
                ? "mis à jour \(time)" : "mis à jour \(snapshot.updatedAt.formatted(.dateTime.weekday(.wide))) \(time)"
            Text(verbatim: text).foregroundStyle(isStale ? Ink.stale : Ink.muted)
        } else {
            Text(verbatim: "ouvre Vigie")
        }
    }

    private var spoken: String {
        "Recovery \(recovery), Strain \(strain), Sommeil \(sleep)"
    }

    private func labelled(_ name: String, _ ring: some View) -> some View {
        VStack(spacing: 3) {
            ring
            Text(verbatim: name).font(.system(size: 10, weight: .semibold)).foregroundStyle(Ink.muted)
        }
    }

    /// A missing figure keeps an empty grey ring.
    private func ring(
        _ text: String, fraction: Double?, ink: Color, side: CGFloat = 62, line: CGFloat = 6, font: CGFloat = 16
    ) -> some View {
        ZStack {
            Circle().stroke(Ink.track, lineWidth: line)
            if let fraction {
                Circle()
                    .trim(from: 0, to: min(1, max(0, fraction)))
                    .stroke(ink, style: StrokeStyle(lineWidth: line, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            Text(verbatim: text)
                .font(.system(size: font, weight: .heavy).monospacedDigit())
                .foregroundStyle(fraction == nil ? Ink.muted : .white)
                .minimumScaleFactor(0.6)
        }
        .frame(width: side, height: side)
    }
}
