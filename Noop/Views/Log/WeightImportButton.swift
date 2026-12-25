import NoopCore
import SwiftUI
import UniformTypeIdentifiers

/// Weigh-ins from a spreadsheet exported as CSV. Nothing is written before the user confirms.
struct WeightImportButton: View {
    /// What the file holds, said before anything is done with it.
    private struct Report {
        let title: String
        let message: String
        var additions: [WeightEntry] = []
    }

    private static let maxBytes = 1_000_000

    @Environment(AppState.self) private var appState
    @State private var isChoosing = false
    @State private var report: Report?

    var body: some View {
        Button {
            isChoosing = true
        } label: {
            Label("Importer un fichier", systemImage: "square.and.arrow.down")
        }
        .buttonStyle(.noopPill)
        .fileImporter(isPresented: $isChoosing, allowedContentTypes: [.commaSeparatedText, .plainText]) { result in
            if case .success(let url) = result { report = read(url) }
        }
        .alert(
            report?.title ?? "",
            isPresented: Binding(get: { report != nil }, set: { if !$0 { report = nil } }),
            presenting: report
        ) { report in
            if report.additions.isEmpty {
                Button("OK", role: .cancel) {}
            } else {
                Button("Ajouter") { appState.addWeights(report.additions) }
                Button("Annuler", role: .cancel) {}
            }
        } message: { report in
            Text(verbatim: report.message)
        }
    }

    private func read(_ url: URL) -> Report {
        let unreadable = String(localized: "Fichier illisible")
        let isScoped = url.startAccessingSecurityScopedResource()
        defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
        if let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > Self.maxBytes {
            return Report(title: unreadable, message: String(localized: "Le fichier dépasse 1 Mo."))
        }
        // Excel on Windows does not write UTF-8 by default.
        guard let data = try? Data(contentsOf: url), data.count <= Self.maxBytes,
              let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .windowsCP1252)
        else { return Report(title: unreadable, message: String(localized: "Le fichier n'a pas pu être ouvert.")) }
        return report(of: WeightLog.readCSV(text, today: LocalDay.today))
    }

    private func report(of file: WeightImport) -> Report {
        let additions = WeightLog.additions(file.entries, to: appState.weights)
        var lines: [String] = []
        if let first = additions.first, let last = additions.last {
            let from = DayKey.withYear(first.date)
            let to = DayKey.withYear(last.date)
            lines.append(additions.count == 1
                ? String(localized: "Une pesée à ajouter, le \(from).")
                : String(localized: "\(additions.count) pesées à ajouter, du \(from) au \(to)."))
        } else if file.entries.isEmpty {
            lines.append(String(localized: "Aucune pesée n'a été trouvée dans ce fichier."))
        }
        let kept = file.entries.count - additions.count
        if kept > 0 {
            lines.append(String(localized: "\(kept) jours ont déjà une pesée et restent inchangés."))
        }
        if file.unreadableLines > 0 {
            lines.append(String(localized: "\(file.unreadableLines) lignes n'ont pas pu être lues."))
        }
        let title = !additions.isEmpty
            ? String(localized: "Importer les pesées ?")
            : file.entries.isEmpty ? String(localized: "Fichier illisible") : String(localized: "Rien à ajouter")
        return Report(title: title, message: lines.joined(separator: "\n"), additions: additions)
    }
}
