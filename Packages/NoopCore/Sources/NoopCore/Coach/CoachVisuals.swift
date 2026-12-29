import Foundation

public enum CoachShowParser {
    private static let trendDays = [7, 14, 30]

    private struct Raw: Decodable {
        struct Step: Decodable {
            let label: String?
            let detail: String?
        }
        let type: String
        let metrics: [String]?
        let days: Double?
        let title: String?
        let steps: [Step]?
    }

    /// Separates the text to show from the visuals it asks for. An unusable tag is dropped.
    public static func split(_ reply: String) -> (text: String, requests: [CoachVisualRequest]) {
        var requests: [CoachVisualRequest] = []
        for match in reply.matches(of: /(?s)<show>(.*?)<\/show>/) {
            guard let request = request(from: String(match.output.1)), !requests.contains(request) else { continue }
            requests.append(request)
        }
        let text = reply
            .replacing(/(?s)<show>.*?<\/show>/, with: "")
            // An answer cut short can leave a tag open.
            .replacing(/(?s)<show>.*$/, with: "")
            .replacing("</show>", with: "")
            .replacing(/\n[ \t]*\n(?:[ \t]*\n)+/, with: "\n\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return (text, requests)
    }

    private static func request(from json: String) -> CoachVisualRequest? {
        guard let raw = try? JSONDecoder().decode(Raw.self, from: Data(json.utf8)) else { return nil }
        var metrics: [CoachMetric] = []
        for metric in (raw.metrics ?? []).compactMap(CoachMetric.init(rawValue:)) where !metrics.contains(metric) {
            metrics.append(metric)
        }
        switch raw.type {
        case "trend":
            guard !metrics.isEmpty else { return nil }
            let asked = raw.days ?? 7
            let days = trendDays.min { abs(Double($0) - asked) < abs(Double($1) - asked) } ?? 7
            return .trend(Array(metrics.prefix(2)), days: days)
        case "figures":
            return metrics.isEmpty ? nil : .figures(Array(metrics.prefix(4)))
        case "macros":
            return .macros
        case "plan":
            let title = cut(raw.title, to: 60)
            let steps = (raw.steps ?? []).compactMap { step -> CoachPlanStep? in
                let label = cut(step.label, to: 40)
                return label.isEmpty ? nil : CoachPlanStep(label: label, detail: cut(step.detail, to: 80))
            }
            guard !title.isEmpty, steps.count >= 2 else { return nil }
            return .plan(title: title, steps: Array(steps.prefix(6)))
        default:
            return nil
        }
    }

    private static func cut(_ text: String?, to limit: Int) -> String {
        String((text ?? "").trimmingCharacters(in: .whitespacesAndNewlines).prefix(limit))
    }
}

extension CoachVisualData {
    private static let limit = 2

    /// The visuals that have something to show, at most two.
    func visuals(for requests: [CoachVisualRequest]) -> [CoachVisual] {
        Array(requests.compactMap(visual(for:)).prefix(Self.limit))
    }

    func visual(for request: CoachVisualRequest) -> CoachVisual? {
        switch request {
        case .trend(let metrics, let days):
            let drawn = metrics.compactMap { metric -> CoachVisual.Series? in
                let points = Array((series[metric] ?? []).suffix(days))
                guard points.filter({ $0.value != nil }).count >= 2 else { return nil }
                return CoachVisual.Series(metric: metric, points: points)
            }
            return drawn.isEmpty ? nil : .trend(drawn)
        case .figures(let metrics):
            let readings = metrics.compactMap { metric in
                today(metric).map { CoachVisual.Reading(metric: metric, value: $0, range: ranges[metric]) }
            }
            return readings.isEmpty ? nil : .figures(readings)
        case .macros:
            return eatenToday.map { .macros(eaten: $0, targets: targets) }
        case .plan(let title, let steps):
            return .plan(title: title, steps: steps)
        }
    }

    func today(_ metric: CoachMetric) -> Double? {
        // Weight stays valid until the next weigh-in.
        metric == .weight ? series[metric]?.last { $0.value != nil }?.value : series[metric]?.last?.value
    }
}

extension CoachMetric {
    var promptName: String {
        switch self {
        case .recovery: coreText("récupération")
        case .strain: coreText("strain")
        case .sleep: coreText("sommeil")
        case .hrv: coreText("VFC")
        case .rhr: coreText("FC au repos")
        case .spo2: coreText("oxygène du sang")
        case .respiratory: coreText("fréquence respiratoire")
        case .steps: coreText("pas")
        case .weight: coreText("poids")
        case .skinTemperature: coreText("température de la peau")
        case .burned: coreText("calories dépensées")
        case .eaten: coreText("calories mangées")
        case .protein: coreText("protéines")
        case .fat: coreText("lipides")
        case .netCarbs: coreText("glucides nets")
        }
    }
}

extension CoachVisual {
    /// Reminds the coach of what it showed, without the values.
    var historyNote: String {
        let content = switch self {
        case .trend(let series):
            coreText("courbe \(series.map(\.metric.promptName).joined(separator: ", ")) sur \(String(series.first?.points.count ?? 0)) jours")
        case .figures(let readings):
            coreText("chiffres du jour : \(readings.map(\.metric.promptName).joined(separator: ", "))")
        case .macros:
            coreText("mangé aujourd'hui contre l'objectif")
        case .plan(let title, let steps):
            coreText("plan « \(title) » : \(steps.map(\.label).joined(separator: ", "))")
        }
        return coreText("[Affiché : \(content)]")
    }
}

/// How the coach must answer and what it can show. Sent after the measurements, and never cut.
enum CoachAnswerStyle {
    static func instructions(_ data: CoachVisualData, today: String = LocalDay.today) -> String {
        var measured: [(metric: CoachMetric, days: Int, today: Bool)] = []
        for metric in CoachMetric.allCases {
            let days = (data.series[metric] ?? []).filter { $0.value != nil }.count
            if days > 0 { measured.append((metric, days, data.today(metric) != nil)) }
        }
        let ofTheDay = measured.filter(\.today).map(\.metric)

        var tools: [String] = []
        if measured.contains(where: { $0.days >= 2 }) {
            tools.append(coreText("<show>{\"type\":\"trend\",\"metrics\":[\"recovery\"],\"days\":7}</show> : courbe de 1 ou 2 mesures sur 7, 14 ou 30 jours, avec au moins 2 jours mesurés ;"))
        }
        if !ofTheDay.isEmpty {
            tools.append(coreText("<show>{\"type\":\"figures\",\"metrics\":[\"recovery\",\"sleep\"]}</show> : 1 à 4 chiffres du jour ;"))
        }
        if data.eatenToday != nil {
            tools.append(coreText("<show>{\"type\":\"macros\"}</show> : mangé aujourd'hui contre l'objectif ;"))
        }
        tools.append(coreText("<show>{\"type\":\"plan\",\"title\":\"Séance du jour\",\"steps\":[{\"label\":\"Échauffement\",\"detail\":\"10 min, tranquille\"},{\"label\":\"Course\",\"detail\":\"25 min, tu peux parler\"}]}</show> : 2 à 6 étapes ; title 60 caractères au plus, label 40, detail 80."))

        let isEn = AppLanguage.current == .english
        let styleBlock = isEn
            ? """
            === RESPONSE FORMAT (TAKES PRIORITY OVER EVERYTHING ELSE) ===
            The athlete reads on their phone. Use clear, direct, everyday wording.
            - First line: the concise takeaway, 15 words at most, no heading or #.
            - With a visual: follow with 1 to 2 short sentences covering key items not shown in the visual (e.g. steps vs goal, strain vs target, remaining protein) and what to do. Without a visual: 2 to 3 short sentences. Never use bullet points.
            - 65 words total by default, up to 140 for a full day recap or when the athlete asks for details.
            - Do not repeat numbers already shown in the visual, but cite key numbers absent from the visual when they answer the question.
            - Avoid jargon (ACWR, z-score, ln(rMSSD), CV, Z2) unless the athlete uses it.
            - Judge trends by comparing averages, never a single day.
            - If a value is missing: say so in one sentence, never invent anything.
            - Illness or overload risk: state it clearly.
            """
            : """
            === FORME DE LA RÉPONSE (PASSE AVANT TOUT LE RESTE) ===
            L'athlète lit sur son téléphone. Tutoie, avec des mots simples et directs.
            - Première ligne : la réponse synthétique, 15 mots au plus, sans titre ni #.
            - Avec un visuel : ensuite 1 à 2 phrases courtes qui complètent ce qui n'est pas dans le visuel (ex. pas vs objectif, strain vs cible, protéines restantes) et disent quoi faire. Sans visuel : 2 à 3 phrases courtes. Jamais de puces.
            - 65 mots en tout par défaut, jusqu'à 140 pour un bilan global de la journée ou si l'athlète demande des détails.
            - Ne répète pas inutilement un chiffre déjà montré dans le visuel, mais cite les chiffres clés absents du visuel quand ils répondent à la question.
            - Pas de jargon (ACWR, z-score, ln(rMSSD), CV, Z2) sauf si l'athlète emploie le mot.
            - Une tendance se juge en comparant les moyennes, jamais sur un seul jour.
            - Une donnée manque : dis-le en une phrase, n'invente rien.
            - Risque de maladie ou de surcharge : dis-le clairement.
            """
        let visualDateNote: String
        if let visualDate = data.date, visualDate != today {
            visualDateNote = isEn
                ? "\nNote: visuals reflect \(visualDate). Do not emit <show> type \"figures\" when answering about today (\(today))."
                : "\nNote : les visuels affichent les mesures du \(visualDate). N'utilise pas <show> de type \"figures\" si tu réponds sur aujourd'hui (\(today))."
        } else {
            visualDateNote = ""
        }
        var blocks = [
            styleBlock,
            coreText("""
            === VISUELS ===
            Pour afficher un visuel, écris une balise sur sa propre ligne : l'app la remplace par un dessin avec les vraies valeurs. N'écris jamais de valeur dans une balise. 2 visuels au plus. Ne parle pas de ces balises.
            """) + visualDateNote + "\n" + tools.joined(separator: "\n"),
        ]
        if measured.isEmpty {
            blocks.append(coreText("Aucune mesure ne peut être dessinée : seul plan reste possible."))
        } else {
            let lines = measured.map { entry in
                var line = coreText("- \(entry.metric.rawValue) (\(entry.metric.promptName)) : \(String(entry.days))")
                if entry.today { line += coreText(", dont le jour choisi") }
                return line + averages(data.series[entry.metric] ?? [])
            }
            blocks.append(([coreText("Mesures dessinables (jours mesurés sur 30) :")] + lines).joined(separator: "\n"))
        }
        blocks.append(example(ofTheDay))
        return blocks.joined(separator: "\n\n")
    }

    /// So that the sentence under a chart agrees with it.
    private static func averages(_ points: [TrendPoint]) -> String {
        guard let month = PeriodStats(points), month.count > 1 else { return "" }
        func figure(_ value: Double) -> String { String(format: "%.1f", value) }
        let whole = coreText(", moyenne 30 jours \(figure(month.average))")
        guard let week = PeriodStats(Array(points.suffix(7))) else { return whole }
        return whole + coreText(", 7 derniers jours \(figure(week.average))")
    }

    private static func example(_ ofTheDay: [CoachMetric]) -> String {
        let tag = ofTheDay.isEmpty
            ? #"<show>{"type":"plan","title":"\#(coreText("Ce soir"))","steps":[{"label":"\#(coreText("Dîner"))","detail":"\#(coreText("léger"))"},{"label":"\#(coreText("Coucher"))","detail":"\#(coreText("plus tôt"))"}]}</show>"#
            : #"<show>{"type":"figures","metrics":[\#(ofTheDay.prefix(2).map { "\"\($0.rawValue)\"" }.joined(separator: ","))]}</show>"#
        return [
            coreText("Exemple de réponse :"),
            coreText("Journée calme aujourd'hui."),
            tag,
            coreText("Marche 30 minutes et couche-toi tôt."),
        ].joined(separator: "\n")
    }
}
