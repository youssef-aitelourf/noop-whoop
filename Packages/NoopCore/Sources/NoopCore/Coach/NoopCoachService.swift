import Foundation

public struct NoopCoachService: Sendable {
    public static let defaultAnthropicModel = "claude-sonnet-5-6"
    public static let defaultOpenAIModel = "gpt-6.1-terra"
    public static let defaultGeminiModel = "gemini-4-hydrogen"
    public static let defaultOpenRouterModel = "google/gemini-4-hydrogen"

    public static let localProviderId = "noop-local"
    public static let localModelDisplayName = "Moteur physiologique local"
    public static let serverProviderId = "noop-server"
    /// Thinking counts in it: room for a long answer with several actions.
    static let outputTokenLimit = 16000
    private static let requestTimeout: TimeInterval = 90

    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    // MARK: - Provider Detection & Key Utilities

    public static func detectProvider(
        apiKey: String?,
        preferred: AiProvider = .auto
    ) -> AiProvider? {
        guard let trimmed = apiKey?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else {
            return nil
        }

        if preferred != .auto {
            return preferred
        }

        if trimmed.hasPrefix("sk-ant-") {
            return .anthropic
        }
        if trimmed.hasPrefix("sk-or-v1-") || trimmed.hasPrefix("sk-or-") {
            return .openrouter
        }
        if trimmed.hasPrefix("AIza") {
            return .gemini
        }
        if trimmed.hasPrefix("sk-") {
            return .openai
        }
        return nil
    }

    public static func maskedKeyPreview(_ apiKey: String?) -> String? {
        guard let trimmed = apiKey?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else {
            return nil
        }

        let suffix4 = String(trimmed.suffix(4))
        if trimmed.hasPrefix("sk-ant-"), trimmed.count > 11 {
            return "sk-ant-••••\(suffix4)"
        }
        if trimmed.hasPrefix("sk-or-"), trimmed.count > 9 {
            return "sk-or-••••\(suffix4)"
        }
        if trimmed.hasPrefix("sk-"), trimmed.count > 7 {
            return "sk-••••\(suffix4)"
        }
        if trimmed.hasPrefix("AIza"), trimmed.count > 8 {
            return "AIza••••\(suffix4)"
        }
        if trimmed.count > 8 {
            return "\(trimmed.prefix(4))••••\(suffix4)"
        }
        return "••••\(trimmed.suffix(min(2, trimmed.count)))"
    }

    public static func resolveEnvironmentApiKey(
        at directory: URL? = nil,
        processEnvironment: [String: String] = ProcessInfo.processInfo.environment
    ) -> String? {
        let dotEnv = loadDotEnvIfPresent(at: directory)
        let candidateKeys = [
            "OPENROUTER_API_KEY",
            "GEMINI_API_KEY",
            "ANTHROPIC_API_KEY",
            "OPENAI_API_KEY",
        ]
        for key in candidateKeys {
            if let val = processEnvironment[key]?.trimmingCharacters(in: .whitespacesAndNewlines), !val.isEmpty {
                return val
            }
            if let val = dotEnv[key]?.trimmingCharacters(in: .whitespacesAndNewlines), !val.isEmpty {
                return val
            }
        }
        return nil
    }

    public static func loadDotEnvIfPresent(at directory: URL? = nil) -> [String: String] {
        let envURL: URL
        if let directory {
            if directory.lastPathComponent == ".env" {
                envURL = directory
            } else {
                envURL = directory.appendingPathComponent(".env")
            }
        } else {
            envURL = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
                .appendingPathComponent(".env")
        }

        guard FileManager.default.fileExists(atPath: envURL.path),
              let raw = try? String(contentsOf: envURL, encoding: .utf8) else {
            return [:]
        }

        var result: [String: String] = [:]
        for line in raw.components(separatedBy: .newlines) {
            var trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty, !trimmed.hasPrefix("#") else { continue }
            if trimmed.hasPrefix("export ") {
                trimmed = String(trimmed.dropFirst("export ".count)).trimmingCharacters(in: .whitespaces)
            }
            guard let eqIndex = trimmed.firstIndex(of: "=") else { continue }
            let key = String(trimmed[..<eqIndex]).trimmingCharacters(in: .whitespaces)
            var value = String(trimmed[trimmed.index(after: eqIndex)...]).trimmingCharacters(in: .whitespaces)

            if (value.hasPrefix("\"") && value.hasSuffix("\"")) || (value.hasPrefix("'") && value.hasSuffix("'")),
               value.count >= 2 {
                value = String(value.dropFirst().dropLast())
            }
            if !key.isEmpty {
                result[key] = value
            }
        }
        return result
    }

    /// True when the athlete's question explicitly asks about today / current status rather than a past day.
    public static func asksAboutToday(_ question: String) -> Bool {
        let q = question
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "fr_FR"))
            .replacingOccurrences(of: "’", with: "'")
        let pastMarkers = ["hier", "yesterday", "avant-hier", "day before"]
        if pastMarkers.contains(where: { q.contains($0) }) {
            return false
        }
        let todayMarkers = [
            "aujourd'hui", "aujourdhui", "today",
            "ce soir", "tonight", "ce matin", "this morning",
            "maintenant", "right now", "en ce moment",
            "du jour", "of the day",
            "mes objectifs", "my goals",
            "ou j'en suis", "where am i", "how am i doing",
        ]
        return todayMarkers.contains(where: { q.contains($0) })
    }

    /// Where the question comes from, as lightweight context rather than a hard restriction.
    static func pageLine(_ page: AppPage) -> String {
        let name = switch page {
        case .home: coreText("Accueil")
        case .activity: coreText("Activité")
        case .sleep: coreText("Sommeil")
        case .nutrition: coreText("Nutrition")
        }
        if AppLanguage.current == .english {
            return "Context: the athlete opened the coach from the \"\(name)\" page. If the question is general (e.g., \"how am I doing today\", \"my goals\", \"recap\"), cover the whole day (recovery, strain, steps, sleep, and nutrition) without limiting yourself to that page."
        }
        return "Contexte : l'athlète ouvre le coach depuis la page « \(name) ». Si sa question est générale (ex. « où j'en suis », « mes objectifs », « bilan »), réponds sur l'ensemble de la journée (récupération, strain, pas, sommeil et nutrition), sans te limiter à cette page."
    }

    // MARK: - Physiological System Prompt

    public func buildSystemPrompt(
        snapshot: DashboardSnapshot,
        selectedDate: String,
        athleteMemory: [CoachMemoryItem] = [],
        phone: CoachPhoneData = CoachPhoneData(),
        today: String = LocalDay.today
    ) -> String {
        let telemetry = CoachTelemetryBuilder.build(
            snapshot: snapshot,
            selectedDate: selectedDate,
            athleteMemory: athleteMemory,
            phone: phone.days[selectedDate]
        )
        return buildSystemPrompt(
            snapshot: snapshot, selectedDate: selectedDate, telemetry: telemetry, phone: phone, today: today
        )
    }

    private func buildSystemPrompt(
        snapshot: DashboardSnapshot,
        selectedDate: String,
        telemetry: CoachTelemetryContext,
        phone: CoachPhoneData,
        today: String = LocalDay.today
    ) -> String {
        guard snapshot.mode == .synthetic else {
            return realDataPrompt(
                snapshot: snapshot, selectedDate: selectedDate, telemetry: telemetry, phone: phone, today: today
            )
        }
        let day = snapshot.days.first(where: { $0.date == selectedDate }) ?? snapshot.latestDay
        let b = snapshot.baselines
        let sourceLabel: String
        switch snapshot.mode {
        case .bluetooth, .phone:
            sourceLabel = "WHOOP 4.0 Direct BLE"
        case .synthetic:
            sourceLabel = coreText("Simulateur physiologique (\(snapshot.scenario.title))")
        case .live:
            sourceLabel = coreText("WHOOP 4.0 Live (API officielle v2)")
        }

        let recScoreText = day.recovery?.score.map { "\(Int($0.recoveryScore.rounded()))%" } ?? coreText("En attente")
        let hrvText = day.recovery?.score?.hrvRmssdMilli.map { String(format: "%.1f ms", $0) } ?? "N/A"
        let rhrText = day.recovery?.score.map { "\(Int($0.restingHeartRate.rounded())) bpm" } ?? "N/A"
        let spo2Text: String = {
            guard let score = day.recovery?.score, let spo2 = score.spo2Percentage else { return "N/A" }
            let base = String(format: "%.1f%%", spo2)
            return score.spo2IsCandidateEstimate ? "\(base) (est. bracelet non validée)" : base
        }()
        let skinText = day.recovery?.score?.skinTempCelsius.map { String(format: "%.2f °C", $0) } ?? "N/A"
        let strainText = day.cycle?.score.map { String(format: "%.1f / 21", $0.strain) } ?? "0.0 / 21"

        // 7-day window trends vs 30-day baselines
        let recent7 = Array(snapshot.days.suffix(7))
        let rec7Scores = recent7.compactMap { $0.recovery?.score }
        let avgRec7 = Self.mean(rec7Scores.map(\.recoveryScore), fallback: b.avgRecovery)
        let avgHrv7 = Self.mean(rec7Scores.compactMap(\.hrvRmssdMilli), fallback: b.avgHrv)
        // Zero stands for no measure.
        let hrvMeanText = { (value: Double) in value > 0 ? String(format: "%.1f ms", value) : "N/A" }
        let avgRhr7 = Self.mean(rec7Scores.map(\.restingHeartRate), fallback: b.avgRhr)
        let avgStrain7 = Self.mean(recent7.compactMap { $0.cycle?.score?.strain }, fallback: b.avgStrain)
        let avgDebt7Min = Int((Self.mean(recent7.map { Double($0.sleepDebtMilli) }, fallback: 0.0) / 60_000.0).rounded())

        // Sleep details
        let sleepLine: String
        if let sleepScore = day.sleep?.score {
            let st = sleepScore.stageSummary
            let swsMin = st.totalSlowWaveSleepTimeMilli / 60_000
            let remMin = st.totalRemSleepTimeMilli / 60_000
            let lightMin = st.totalLightSleepTimeMilli / 60_000
            let awakeMin = st.totalAwakeTimeMilli / 60_000
            sleepLine = coreText("""
            Sommeil : \(Self.formatHoursMinutes(milli: day.sleepDurationMilli)) dormi sur \(Self.formatHoursMinutes(milli: day.sleepNeededMilli)) requis \
            (Performance \(String(Int(sleepScore.sleepPerformancePercentage.rounded())))%, Efficacité \(String(format: "%.1f%%", sleepScore.sleepEfficiencyPercentage)), \
            Dette \(Self.formatHoursMinutes(milli: day.sleepDebtMilli)), Resp. \(sleepScore.respiratoryRate.map { String(format: "%.1f rpm", $0) } ?? "N/A")). \
            Stades : SWS profond \(String(swsMin)) min, REM paradoxal \(String(remMin)) min, Léger \(String(lightMin)) min, Éveil \(String(awakeMin)) min (\(String(st.disturbanceCount)) perturbations).
            """)
        } else {
            sleepLine = coreText("Sommeil : Aucune nuit complète enregistrée pour cette date.")
        }

        // Workouts details
        let workoutsBlock: String
        if day.workouts.isEmpty {
            workoutsBlock = coreText("Aucune séance enregistrée sur cette journée.")
        } else {
            workoutsBlock = day.workouts.map { w in
                let meta = WhoopSports.meta(for: w.sportId, fallbackName: w.sportName)
                if let s = w.score {
                    let mins = max(1, s.zoneDurations.totalMilli / 60_000)
                    let z45Min = (s.zoneDurations.zoneFourMilli + s.zoneDurations.zoneFiveMilli) / 60_000
                    return coreText("- \(meta.localizedName) (\(String(mins)) min) : Strain \(String(format: "%.1f", s.strain)), FC moy \(String(s.averageHeartRate)) bpm / max \(String(s.maxHeartRate)) bpm, \(String(Int((s.kilojoules / 4.184).rounded()))) kcal, Z4-Z5 \(String(z45Min)) min")
                } else {
                    return coreText("- \(meta.localizedName) (score en attente)")
                }
            }.joined(separator: "\n")
        }

        // Health monitor summary
        let healthLines = snapshot.healthMonitor.map { m in
            let sign = m.delta >= 0 ? "+" : ""
            return coreText("- \(m.shortName) : \(String(m.value)) \(m.unit) (baseline \(String(m.baseline)) \(m.unit), écart \(sign)\(String(m.delta)), statut : \(m.status.label))")
        }.joined(separator: "\n")

        // Journal & top habit impacts. Without any entry (journal turned off), the coach does not mention it.
        let hasJournal = Self.hasJournalData(snapshot)
        let activeHabitsToday: String
        if let entry = day.journal {
            let checked = NoopHabits.definitions
                .filter { entry.habits[$0.key] == true }
                .map(\.label)
            let listText = checked.isEmpty ? coreText("Aucune habitude cochée") : checked.joined(separator: ", ")
            let noteText = entry.notes.isEmpty ? "" : coreText(" | Note : \"\(entry.notes)\"")
            activeHabitsToday = "\(listText)\(noteText)"
        } else {
            activeHabitsToday = coreText("Non renseigné")
        }

        let topImpacts = snapshot.habitImpacts
            .filter { $0.deltaRecovery != nil }
            .prefix(6)
            .map { imp -> String in
                let dRec = imp.deltaRecovery ?? 0
                let recSign = dRec >= 0 ? "+" : ""
                guard let dHrv = imp.deltaHrv else {
                    return coreText("- \(imp.label) (\(String(imp.occurrences))x) : \(recSign + String(format: "%.1f", dRec))% Recovery")
                }
                let hrvSign = dHrv >= 0 ? "+" : ""
                return coreText("- \(imp.label) (\(String(imp.occurrences))x) : \(recSign)\(String(format: "%.1f", dRec))% Recovery, \(hrvSign)\(String(format: "%.1f", dHrv)) ms VFC")
            }
            .joined(separator: "\n")

        let impactsBlock = hasJournal
            ? "\n\n" + coreText("=== IMPACTS MESURÉS DU JOURNAL (CORRÉLATIONS J+1) ===") + "\n"
                + (topImpacts.isEmpty ? coreText("Données insuffisantes (< 2 occurrences par habitude).") : topImpacts)
            : ""

        // Sports-science telemetry block
        let lnTodayStr = telemetry.lnRmssdToday.map { String(format: "%.2f", $0) } ?? "N/A"
        let ln7Str = telemetry.lnRmssd7dAvg.map { String(format: "%.2f", $0) } ?? "N/A"
        let ln28Str = telemetry.lnRmssd28dBaseline.map { String(format: "%.2f", $0) } ?? "N/A"
        let hrvZStr = telemetry.hrvZScore.map { String(format: "%+.2f", $0) } ?? "N/A"
        let hrvCVStr = telemetry.hrvCV7dPct.map { String(format: "%.1f%%", $0) } ?? "N/A"
        let rhrZStr = telemetry.rhrZScore.map { String(format: "%+.2f", $0) } ?? "N/A"

        // Examples have every value.
        let zd = telemetry.zoneDistribution7d ?? ZoneDistribution(
            z1Minutes: 0, z2Minutes: 0, z3Minutes: 0, z4Minutes: 0, z5Minutes: 0, polarizedLowIntensityPct: 0
        )
        let swsPctStr = telemetry.swsDeepPct.map { String(format: "%.1f%%", $0) } ?? "N/A"
        let remPctStr = telemetry.remPct.map { String(format: "%.1f%%", $0) } ?? "N/A"
        let driftStr = telemetry.circadianMidpointDriftMin.map { String(format: "%.0f min", $0) } ?? "N/A"
        let disturbStr = telemetry.disturbancesPerHour.map { String(format: "%.1f/h", $0) } ?? "N/A"

        let tempDeltaStr = telemetry.skinTempDeltaC.map { String(format: "%+.2f°C", $0) } ?? "N/A"
        let respDeltaStr = telemetry.respiratoryRateDeltaRpm.map { String(format: "%+.1f rpm", $0) } ?? "N/A"
        let triggersText = telemetry.illnessTriggers.isEmpty
            ? coreText("Aucun déclencheur actif")
            : telemetry.illnessTriggers.joined(separator: " ; ")

        let memoryBlock: String
        if telemetry.athleteMemory.isEmpty {
            memoryBlock = coreText("Aucune note persistante enregistrée.")
        } else {
            memoryBlock = telemetry.athleteMemory
                .map { "- [\($0.category.label)] \($0.content)" }
                .joined(separator: "\n")
        }

        return coreText("""
        Tu es un coach de performance physiologique et de récupération basé sur les données WHOOP 4.0 et la science du sport (Plews/Buchheit, Gabbett, Foster, Seiler).
        Réponds en français naturel, précis, athlétique et directement exploitable.
        Fonde tes conseils sur les chiffres réels du dossier ci-dessous, sans les réciter (Recovery, Strain, VFC/HRV, ln(rMSSD), CV VFC, ACWR, Monotonie, Polarisation 80/20, SWS, REM, dérive circadienne, risques biométriques\(hasJournal ? coreText(", impacts du Journal") : "") et mémoire athlète).

        === PROFIL ATHLÈTE & SOURCE ===
        Athlète : \(snapshot.profile.firstName) \(snapshot.profile.lastName)
        Mensurations : \(String(format: "%.2f m", snapshot.bodyMeasurement.heightMeter)), \(String(format: "%.1f kg", snapshot.bodyMeasurement.weightKilogram)), FC max \(String(snapshot.bodyMeasurement.maxHeartRate)) bpm
        Source des données : \(sourceLabel)

        === JOURNÉE SÉLECTIONNÉE (\(day.date)) ===
        Recovery : \(recScoreText) (\(day.recoveryZone.label)) | VFC : \(hrvText) | FC repos : \(rhrText) | SpO2 : \(spo2Text) | Temp. cutanée : \(skinText)
        Cible Strain recommandée : \(String(format: "%.1f", day.strainTarget.min))–\(String(format: "%.1f", day.strainTarget.max)) (\(day.strainTarget.label))
        Strain du cycle : \(strainText) | Dépense : \(String(day.caloriesBurned)) kcal
        \(sleepLine)\(hasJournal ? "\n" + coreText("Journal du jour : \(activeHabitsToday)") : "")

        === TÉLÉMÉTRIE PHYSIOLOGIQUE AVANCÉE (SPORTS SCIENCE) ===
        - Système Nerveux Autonome (Plews & Buchheit) : ln(rMSSD) jour \(lnTodayStr) | moy 7j \(ln7Str) | baseline 28j \(ln28Str) | HRV z-score \(hrvZStr) | HRV CV 7j \(hrvCVStr) (stable < 8%) | RHR z-score \(rhrZStr)
        - Charge & Adaptation (Gabbett / Foster) : Charge aiguë 7j \(Self.figure(telemetry.acuteLoad7d, "%.1f")) | Charge chronique 28j \(Self.figure(telemetry.chronicLoad28d, "%.1f")) | ACWR \(Self.figure(telemetry.acwr)) (zone optimale 0.8–1.3 ; >1.5 surcharge) | Indice de monotonie 7j \(Self.figure(telemetry.monotonyIndex7d)) (alerte >2.0) | Séances 7j : \(String(telemetry.workoutsLast7dCount ?? 0))
        - Polarisation 7j (Seiler 80/20) : Z1 \(String(zd.z1Minutes)) min, Z2 \(String(zd.z2Minutes)) min, Z3 \(String(zd.z3Minutes)) min, Z4 \(String(zd.z4Minutes)) min, Z5 \(String(zd.z5Minutes)) min | Basse intensité (Z1+Z2) : \(String(format: "%.1f%%", zd.polarizedLowIntensityPct))
        - Architecture Sommeil & Circadienne : SWS profond \(swsPctStr) (cible 15–22%) | REM \(remPctStr) (cible 20–25%) | Dérive circadienne 7j (midpoint drift) : \(driftStr) | Perturbations : \(disturbStr)
        - Détection Précoce Maladie & Stress : Risque \((telemetry.illnessRiskLevel ?? .low).label) | Écart Temp. \(tempDeltaStr) | Écart Resp. \(respDeltaStr) | SpO2 \(spo2Text) | Déclencheurs : \(triggersText)

        === MÉMOIRE ATHLÈTE (OBJECTIFS, BLESSURES, PRÉFÉRENCES) ===
        \(memoryBlock)

        === SÉANCES DU JOUR ===
        \(workoutsBlock)

        === HEALTH MONITOR WHOOP 4.0 (DERNIER JOUR) ===
        \(healthLines)

        === TENDANCES 7 JOURS VS BASELINE 30 JOURS ===
        - Recovery moyenne : 7j \(String(format: "%.0f%%", avgRec7)) vs 30j \(String(format: "%.0f%%", b.avgRecovery))
        - VFC (HRV) moyenne : 7j \(hrvMeanText(avgHrv7)) vs 30j \(hrvMeanText(b.avgHrv)) (±\(String(format: "%.1f", b.hrvStdDev)) ms)
        - FC repos (RHR) moyenne : 7j \(String(format: "%.1f bpm", avgRhr7)) vs 30j \(String(format: "%.1f bpm", b.avgRhr)) (±\(String(format: "%.1f", b.rhrStdDev)) bpm)
        - Strain moyen : 7j \(String(format: "%.1f", avgStrain7)) vs 30j \(String(format: "%.1f", b.avgStrain))
        - Sommeil moyen 30j : \(String(format: "%.2f h", b.avgSleepHours)) (Perf. \(String(format: "%.0f%%", b.avgSleepPerformance))) | Dette moyenne 7j : \(String(avgDebt7Min)) min\(impactsBlock)
        """)
    }

    // MARK: - Multi-Provider & Local Physiological Coach Reply

    public func reply(
        userMessage: String,
        history: [CoachMessage],
        snapshot: DashboardSnapshot,
        selectedDate: String,
        apiKey: String?,
        provider: AiProvider = .auto,
        customModel: String? = nil,
        athleteMemory: [CoachMemoryItem] = [],
        nutrition: CoachNutritionContext? = nil,
        server: CoachServerRoute? = nil,
        phone: CoachPhoneData = CoachPhoneData(),
        visualData: CoachVisualData = CoachVisualData(),
        actions: CoachActionContext = CoachActionContext(),
        page: AppPage? = nil
    ) async -> CoachMessage {
        // Everything that follows is written in the language of the question, the local answers too.
        await AppLanguage.$override.withValue(CoachLanguage.resolved(question: userMessage, history: history)) {
            await answer(
                userMessage: userMessage, history: history, snapshot: snapshot, selectedDate: selectedDate, apiKey: apiKey, provider: provider, customModel: customModel,
                athleteMemory: athleteMemory, nutrition: nutrition, server: server, phone: phone, visualData: visualData, actions: actions, page: page
            )
        }
    }

    private func answer(
        userMessage: String,
        history: [CoachMessage],
        snapshot: DashboardSnapshot,
        selectedDate: String,
        apiKey: String?,
        provider: AiProvider,
        customModel: String?,
        athleteMemory: [CoachMemoryItem],
        nutrition: CoachNutritionContext?,
        server: CoachServerRoute?,
        phone: CoachPhoneData,
        visualData: CoachVisualData,
        actions: CoachActionContext,
        page: AppPage?
    ) async -> CoachMessage {
        let trimmedMessage = userMessage.trimmingCharacters(in: .whitespacesAndNewlines)
        let effectiveQuestion = trimmedMessage.isEmpty ? coreText("Fais-moi un bilan physiologique du jour.") : trimmedMessage
        let telemetry = CoachTelemetryBuilder.build(
            snapshot: snapshot,
            selectedDate: selectedDate,
            athleteMemory: athleteMemory,
            phone: phone.days[selectedDate]
        )
        let todayDate = nutrition?.today ?? LocalDay.today
        let physiologyPrompt = buildSystemPrompt(
            snapshot: snapshot,
            selectedDate: selectedDate,
            telemetry: telemetry,
            phone: phone,
            today: todayDate
        )
        let nutritionPrompt = nutrition.map { "\n\n" + $0.promptBlock } ?? ""
        // After the measurements, so that it has the last word over them.
        let pagePrompt = page.map { "\n\n" + Self.pageLine($0) } ?? ""
        let rulesPrompt = "\n\n" + CoachAnswerStyle.instructions(visualData, today: todayDate) + nutritionPrompt
            + "\n\n" + CoachActionPrompt.block(actions) + pagePrompt + "\n\n" + CoachLanguage.rule
        let systemPrompt = physiologyPrompt + rulesPrompt

        /// The answer of the local engine, before the reason why the AI service gave none.
        func localReply(banner: String? = nil) -> CoachMessage {
            let answer = localAnswer(
                question: effectiveQuestion,
                snapshot: snapshot,
                selectedDate: selectedDate,
                telemetry: telemetry,
                phone: phone,
                visualData: visualData,
                today: todayDate
            )
            let visuals = visualData.visuals(for: answer.requests)
            return CoachMessage(
                role: .assistant,
                content: banner.map { answer.text + "\n\n" + $0 } ?? answer.text,
                providerUsed: Self.localProviderId,
                modelUsed: Self.localModelDisplayName,
                visuals: visuals.isEmpty ? nil : visuals
            )
        }

        func aiReply(_ responseText: String, provider: String, model: String, isCut: Bool = false) -> CoachMessage {
            // A cut can leave the start of a tag; whole ones are kept, unfinished ones dropped by the parsers.
            let responseText = isCut ? responseText.replacing(/<\/?[a-z]{0,6}$/, with: "") : responseText
            let proposed = CoachActionParser.split(responseText, context: actions)
            let shown = CoachShowParser.split(proposed.text)
            let proposals = proposed.actions.map { CoachProposal(action: $0) }
            let visuals = visualData.visuals(for: shown.requests)
            var content = shown.text
            if content.isEmpty {
                if !proposals.isEmpty {
                    content = coreText("Voici ma proposition.")
                } else if !visuals.isEmpty {
                    content = coreText("Regarde ci-dessous.")
                } else if !isCut {
                    content = coreText("Je n'ai rien à te montrer pour ça.")
                }
            }
            if isCut {
                let note = coreText("_La réponse a été coupée avant la fin._")
                content = content.isEmpty ? note : content + "\n\n" + note
            }
            return CoachMessage(
                role: .assistant,
                content: content,
                providerUsed: provider,
                modelUsed: model,
                proposals: proposals.isEmpty ? nil : proposals,
                visuals: visuals.isEmpty ? nil : visuals
            )
        }

        if let server {
            let turns = Self.normalizeHistory(history, currentQuestion: effectiveQuestion)
                .map { CoachTurn(role: $0.role, content: CoachTurn.cut($0.content, to: CoachTurn.contentLimit)) }
                + [CoachTurn(role: .user, content: CoachTurn.cut(effectiveQuestion, to: CoachTurn.contentLimit))]
            // When too long, the measurements are cut, not the rules after them.
            let room = CoachTurn.instructionsLimit - rulesPrompt.unicodeScalars.count
            let instructions = CoachTurn.cut(
                CoachTurn.cut(physiologyPrompt, to: room) + rulesPrompt, to: CoachTurn.instructionsLimit
            )
            do {
                let answer = try await server(instructions, turns)
                guard !answer.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    throw NoopServerError.unexpectedAnswer
                }
                return aiReply(answer.text, provider: Self.serverProviderId, model: answer.model)
            } catch {
                let reason = (error as? LocalizedError)?.errorDescription
                    ?? coreText("Ton serveur n'a pas répondu.")
                return localReply(banner: coreText("_Note : \(reason) Réponse générée par le moteur physiologique local._"))
            }
        }

        guard let resolvedProvider = Self.detectProvider(apiKey: apiKey, preferred: provider),
              let trimmedKey = apiKey?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmedKey.isEmpty else {
            return localReply()
        }

        let trimmedModel = customModel?.trimmingCharacters(in: .whitespacesAndNewlines)
        let activeModel: String
        switch resolvedProvider {
        case .anthropic:
            activeModel = (trimmedModel?.isEmpty == false) ? trimmedModel! : Self.defaultAnthropicModel
        case .openai, .auto:
            activeModel = (trimmedModel?.isEmpty == false) ? trimmedModel! : Self.defaultOpenAIModel
        case .gemini:
            activeModel = (trimmedModel?.isEmpty == false) ? trimmedModel! : Self.defaultGeminiModel
        case .openrouter:
            activeModel = (trimmedModel?.isEmpty == false) ? trimmedModel! : Self.defaultOpenRouterModel
        }

        let normalizedTurns = Self.normalizeHistory(history, currentQuestion: effectiveQuestion)

        do {
            let answer: Answer
            switch resolvedProvider {
            case .anthropic:
                answer = try await callAnthropic(
                    apiKey: trimmedKey,
                    model: activeModel,
                    systemPrompt: systemPrompt,
                    priorTurns: normalizedTurns,
                    userMessage: effectiveQuestion
                )
            case .openai, .auto:
                answer = try await callOpenAI(
                    apiKey: trimmedKey,
                    model: activeModel,
                    systemPrompt: systemPrompt,
                    priorTurns: normalizedTurns,
                    userMessage: effectiveQuestion
                )
            case .gemini:
                answer = try await callGemini(
                    apiKey: trimmedKey,
                    model: activeModel,
                    systemPrompt: systemPrompt,
                    priorTurns: normalizedTurns,
                    userMessage: effectiveQuestion
                )
            case .openrouter:
                answer = try await callOpenRouter(
                    apiKey: trimmedKey,
                    model: activeModel,
                    systemPrompt: systemPrompt,
                    priorTurns: normalizedTurns,
                    userMessage: effectiveQuestion
                )
            }

            return aiReply(
                answer.text, provider: resolvedProvider.rawValue, model: activeModel, isCut: answer.isCut
            )
        } catch {
            let reason = Self.reason(for: error, provider: resolvedProvider.displayName, model: activeModel)
            return localReply(banner: coreText("_Note : \(reason) Réponse générée par le moteur physiologique local._"))
        }
    }

    // MARK: - Cloud REST API Implementations

    private enum CoachHTTPError: Error {
        case badURL
        case refused(status: Int, body: String)
        case emptyReply
        case cut
        case declined
    }

    private struct Answer {
        let text: String
        let isCut: Bool
    }

    /// Sends the request; the body of a refusal is only read to name its cause, never shown.
    private func data(for request: URLRequest) async throws -> Data {
        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? -1
        guard (200...299).contains(status) else {
            throw CoachHTTPError.refused(status: status, body: String(decoding: data, as: UTF8.self))
        }
        return data
    }

    private static func answer(_ raw: String?, isCut: Bool, isDeclined: Bool) throws -> Answer {
        let text = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            throw isDeclined ? CoachHTTPError.declined : isCut ? .cut : .emptyReply
        }
        return Answer(text: text, isCut: isCut)
    }

    private static func reason(for error: any Error, provider: String, model: String) -> String {
        let badKey = coreText("Clé d'accès refusée par \(provider). Vérifie-la dans les réglages.")
        let noCredit = coreText("Crédit épuisé ou limite atteinte chez \(provider).")
        let unknownModel = coreText("Modèle « \(model) » inconnu chez \(provider).")
        switch error {
        case CoachHTTPError.refused(let status, let body):
            switch status {
            case 401, 403: return badKey
            case 402, 429: return noCredit
            case 404: return unknownModel
            case 500...599: return coreText("\(provider) est surchargé. Réessaie dans un moment.")
            // Some services answer 400 for these.
            case 400 where body.contains("API_KEY_INVALID") || body.contains("API key not valid"): return badKey
            case 400 where body.contains("credit balance"): return noCredit
            case 400 where body.contains("not a valid model"): return unknownModel
            default: return coreText("\(provider) a refusé la demande (erreur \(String(status))).")
            }
        case let error as URLError:
            switch error.code {
            case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed, .internationalRoamingOff:
                return coreText("Pas de connexion internet.")
            case .timedOut:
                return coreText("\(provider) a mis trop de temps à répondre.")
            default:
                return coreText("Impossible de joindre \(provider).")
            }
        case CoachHTTPError.declined:
            return coreText("\(provider) n'a pas voulu répondre à cette question.")
        case CoachHTTPError.cut:
            return coreText("La réponse de \(provider) a été coupée avant de commencer.")
        default:
            return coreText("\(provider) a renvoyé une réponse illisible.")
        }
    }

    private struct NormalizedTurn: Sendable {
        let role: CoachRole
        let content: String
    }

    private static func normalizeHistory(
        _ history: [CoachMessage],
        currentQuestion: String
    ) -> [NormalizedTurn] {
        var slice = Array(history.suffix(14))
        if let last = slice.last,
           last.role == .user,
           last.content.trimmingCharacters(in: .whitespacesAndNewlines) == currentQuestion {
            slice.removeLast()
        }

        var turns: [NormalizedTurn] = []
        for msg in slice {
            let notes = (msg.visuals ?? []).map(\.historyNote) + (msg.proposals ?? []).map(\.historyNote)
            // Why a local answer replaced the AI is for the user only.
            let content = msg.providerUsed == localProviderId
                ? msg.content.replacing(/\n\n_Note[^\n]*_$/, with: "")
                : msg.content
            let text = ([content] + notes)
                .joined(separator: "\n")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { continue }
            // Anthropic & Gemini require conversation turns to begin with a user turn
            if turns.isEmpty && msg.role == .assistant {
                continue
            }
            if let last = turns.last, last.role == msg.role {
                turns[turns.count - 1] = NormalizedTurn(role: msg.role, content: last.content + "\n\n" + text)
            } else {
                turns.append(NormalizedTurn(role: msg.role, content: text))
            }
        }
        // If trailing turn in prior history is also .user, merge or drop so appending currentQuestion keeps alternation
        if let last = turns.last, last.role == .user {
            turns.removeLast()
        }
        return Array(turns.suffix(10))
    }

    // 1. Anthropic Messages API
    private struct AnthropicRequest: Encodable {
        struct Message: Encodable {
            let role: String
            let content: String
        }
        let model: String
        let max_tokens: Int
        let system: String
        let messages: [Message]
    }

    private struct AnthropicResponse: Decodable {
        struct ContentBlock: Decodable {
            let type: String?
            let text: String?
        }
        let content: [ContentBlock]?
        let stop_reason: String?
    }

    private func callAnthropic(
        apiKey: String,
        model: String,
        systemPrompt: String,
        priorTurns: [NormalizedTurn],
        userMessage: String
    ) async throws -> Answer {
        guard let url = URL(string: "https://api.anthropic.com/v1/messages") else {
            throw CoachHTTPError.badURL
        }

        var messages = priorTurns.map {
            AnthropicRequest.Message(role: $0.role == .user ? "user" : "assistant", content: $0.content)
        }
        messages.append(AnthropicRequest.Message(role: "user", content: userMessage))

        let payload = AnthropicRequest(
            model: model,
            max_tokens: Self.outputTokenLimit,
            system: systemPrompt,
            messages: messages
        )

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = Self.requestTimeout
        request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.httpBody = try JSONEncoder().encode(payload)

        let decoded = try JSONDecoder().decode(AnthropicResponse.self, from: try await data(for: request))
        // Thinking blocks come first and are not the answer.
        let text = (decoded.content ?? [])
            .filter { $0.type == nil || $0.type == "text" }
            .compactMap(\.text)
            .joined(separator: "\n")
        return try Self.answer(
            text,
            isCut: ["max_tokens", "model_context_window_exceeded"].contains(decoded.stop_reason),
            isDeclined: decoded.stop_reason == "refusal"
        )
    }

    // 2. OpenAI Chat Completions API
    private struct OpenAIRequest: Encodable {
        struct Message: Encodable {
            let role: String
            let content: String
        }
        let model: String
        let messages: [Message]
    }

    private struct OpenAIResponse: Decodable {
        struct Choice: Decodable {
            struct Message: Decodable {
                let content: String?
            }
            let message: Message
            let finish_reason: String?
        }
        let choices: [Choice]?
    }

    private func callOpenAI(
        apiKey: String,
        model: String,
        systemPrompt: String,
        priorTurns: [NormalizedTurn],
        userMessage: String
    ) async throws -> Answer {
        try await callOpenAICompatible(
            endpoint: "https://api.openai.com/v1/chat/completions",
            apiKey: apiKey,
            model: model,
            systemPrompt: systemPrompt,
            priorTurns: priorTurns,
            userMessage: userMessage
        )
    }

    // 2b. OpenRouter Chat Completions API (OpenAI-compatible)
    private func callOpenRouter(
        apiKey: String,
        model: String,
        systemPrompt: String,
        priorTurns: [NormalizedTurn],
        userMessage: String
    ) async throws -> Answer {
        try await callOpenAICompatible(
            endpoint: "https://openrouter.ai/api/v1/chat/completions",
            apiKey: apiKey,
            model: model,
            systemPrompt: systemPrompt,
            priorTurns: priorTurns,
            userMessage: userMessage,
            extraHeaders: [
                "X-Title": "Performance Coach",
            ]
        )
    }

    private func callOpenAICompatible(
        endpoint: String,
        apiKey: String,
        model: String,
        systemPrompt: String,
        priorTurns: [NormalizedTurn],
        userMessage: String,
        extraHeaders: [String: String] = [:]
    ) async throws -> Answer {
        guard let url = URL(string: endpoint) else {
            throw CoachHTTPError.badURL
        }

        var messages: [OpenAIRequest.Message] = [
            OpenAIRequest.Message(role: "system", content: systemPrompt)
        ]
        for turn in priorTurns {
            messages.append(
                OpenAIRequest.Message(
                    role: turn.role == .user ? "user" : "assistant",
                    content: turn.content
                )
            )
        }
        messages.append(OpenAIRequest.Message(role: "user", content: userMessage))

        let payload = OpenAIRequest(model: model, messages: messages)

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = Self.requestTimeout
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        for (header, value) in extraHeaders {
            request.setValue(value, forHTTPHeaderField: header)
        }
        request.httpBody = try JSONEncoder().encode(payload)

        let decoded = try JSONDecoder().decode(OpenAIResponse.self, from: try await data(for: request))
        let choice = decoded.choices?.first
        return try Self.answer(
            choice?.message.content,
            isCut: choice?.finish_reason == "length",
            isDeclined: choice?.finish_reason == "content_filter"
        )
    }

    // 3. Google Gemini generateContent API
    private struct GeminiRequest: Encodable {
        struct Part: Encodable {
            let text: String
        }
        struct SystemInstruction: Encodable {
            let parts: [Part]
        }
        struct Content: Encodable {
            let role: String
            let parts: [Part]
        }
        struct GenerationConfig: Encodable {
            let maxOutputTokens: Int
        }
        let systemInstruction: SystemInstruction
        let contents: [Content]
        let generationConfig: GenerationConfig
    }

    private struct GeminiResponse: Decodable {
        struct Candidate: Decodable {
            struct Content: Decodable {
                struct Part: Decodable {
                    let text: String?
                }
                let parts: [Part]?
            }
            let content: Content?
            let finishReason: String?
        }
        let candidates: [Candidate]?
    }

    private func callGemini(
        apiKey: String,
        model: String,
        systemPrompt: String,
        priorTurns: [NormalizedTurn],
        userMessage: String
    ) async throws -> Answer {
        let allowedModel = model.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? model
        guard let url = URL(string: "https://generativelanguage.googleapis.com/v1beta/models/\(allowedModel):generateContent") else {
            throw CoachHTTPError.badURL
        }

        var contents = priorTurns.map {
            GeminiRequest.Content(
                role: $0.role == .user ? "user" : "model",
                parts: [GeminiRequest.Part(text: $0.content)]
            )
        }
        contents.append(
            GeminiRequest.Content(
                role: "user",
                parts: [GeminiRequest.Part(text: userMessage)]
            )
        )

        let payload = GeminiRequest(
            systemInstruction: GeminiRequest.SystemInstruction(parts: [GeminiRequest.Part(text: systemPrompt)]),
            contents: contents,
            generationConfig: GeminiRequest.GenerationConfig(maxOutputTokens: Self.outputTokenLimit)
        )

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = Self.requestTimeout
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        // In a header: a URL ends up in logs.
        request.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")
        request.httpBody = try JSONEncoder().encode(payload)

        let decoded = try JSONDecoder().decode(GeminiResponse.self, from: try await data(for: request))
        let candidate = decoded.candidates?.first
        let text = (candidate?.content?.parts ?? [])
            .compactMap(\.text)
            .joined(separator: "\n")
        return try Self.answer(
            text,
            isCut: candidate?.finishReason == "MAX_TOKENS",
            isDeclined: ["SAFETY", "PROHIBITED_CONTENT", "BLOCKLIST", "RECITATION"].contains(candidate?.finishReason)
        )
    }

    // MARK: - Formatting Helpers

    static func hasJournalData(_ snapshot: DashboardSnapshot) -> Bool {
        snapshot.days.contains { $0.journal != nil } || snapshot.habitImpacts.contains { $0.deltaRecovery != nil }
    }

    static func formatHoursMinutes(milli: Int) -> String {
        let totalMinutes = max(0, Int((Double(milli) / 60_000.0).rounded()))
        let h = totalMinutes / 60
        let m = totalMinutes % 60
        return String(format: "%dh%02d", h, m)
    }

    private static func figure(_ value: Double?, _ format: String = "%.2f") -> String {
        value.map { String(format: format, $0) } ?? "N/A"
    }

    static func mean(_ values: [Double], fallback: Double) -> Double {
        guard !values.isEmpty else { return fallback }
        return values.reduce(0.0, +) / Double(values.count)
    }
}
