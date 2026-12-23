import Foundation

public struct NoopCoachService: Sendable {
    public static let defaultAnthropicModel = "claude-sonnet-4-20250514"
    public static let defaultOpenAIModel = "gpt-4.1-mini"
    public static let defaultGeminiModel = "gemini-2.5-flash"
    public static let defaultOpenRouterModel = "google/gemini-2.5-flash"

    public static let localProviderId = "noop-local"
    public static let localModelDisplayName = "Moteur physiologique local"
    public static let serverProviderId = "noop-server"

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

    // MARK: - Physiological System Prompt

    public func buildSystemPrompt(
        snapshot: DashboardSnapshot,
        selectedDate: String,
        athleteMemory: [CoachMemoryItem] = [],
        phone: CoachPhoneData = CoachPhoneData()
    ) -> String {
        let telemetry = CoachTelemetryBuilder.build(
            snapshot: snapshot,
            selectedDate: selectedDate,
            athleteMemory: athleteMemory,
            phone: phone.days[selectedDate]
        )
        return buildSystemPrompt(snapshot: snapshot, selectedDate: selectedDate, telemetry: telemetry, phone: phone)
    }

    private func buildSystemPrompt(
        snapshot: DashboardSnapshot,
        selectedDate: String,
        telemetry: CoachTelemetryContext,
        phone: CoachPhoneData
    ) -> String {
        guard snapshot.mode == .synthetic else {
            return realDataPrompt(snapshot: snapshot, selectedDate: selectedDate, telemetry: telemetry, phone: phone)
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
        let hrvText = day.recovery?.score.map { String(format: "%.1f ms", $0.hrvRmssdMilli) } ?? "N/A"
        let rhrText = day.recovery?.score.map { "\(Int($0.restingHeartRate.rounded())) bpm" } ?? "N/A"
        let spo2Text = day.recovery?.score?.spo2Percentage.map { String(format: "%.1f%%", $0) } ?? "N/A"
        let skinText = day.recovery?.score?.skinTempCelsius.map { String(format: "%.2f °C", $0) } ?? "N/A"
        let strainText = day.cycle?.score.map { String(format: "%.1f / 21", $0.strain) } ?? "0.0 / 21"

        // 7-day window trends vs 30-day baselines
        let recent7 = Array(snapshot.days.suffix(7))
        let rec7Scores = recent7.compactMap { $0.recovery?.score }
        let avgRec7 = Self.mean(rec7Scores.map(\.recoveryScore), fallback: b.avgRecovery)
        let avgHrv7 = Self.mean(rec7Scores.map(\.hrvRmssdMilli), fallback: b.avgHrv)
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
            Dette \(Self.formatHoursMinutes(milli: day.sleepDebtMilli)), Resp. \(String(format: "%.1f rpm", sleepScore.respiratoryRate))). \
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
                let dHrv = imp.deltaHrv ?? 0
                let recSign = dRec >= 0 ? "+" : ""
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
        Réponds exclusivement en français naturel, précis, athlétique et directement exploitable.
        Appuie systématiquement tes conseils sur les chiffres réels du dossier ci-dessous (Recovery, Strain, VFC/HRV, ln(rMSSD), CV VFC, ACWR, Monotonie, Polarisation 80/20, SWS, REM, dérive circadienne, risques biométriques\(hasJournal ? coreText(", impacts du Journal") : "") et mémoire athlète).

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
        - VFC (HRV) moyenne : 7j \(String(format: "%.1f ms", avgHrv7)) vs 30j \(String(format: "%.1f ms", b.avgHrv)) (±\(String(format: "%.1f", b.hrvStdDev)) ms)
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
        visualData: CoachVisualData = CoachVisualData()
    ) async -> CoachMessage {
        let trimmedMessage = userMessage.trimmingCharacters(in: .whitespacesAndNewlines)
        let effectiveQuestion = trimmedMessage.isEmpty ? coreText("Fais-moi un bilan physiologique du jour.") : trimmedMessage
        let telemetry = CoachTelemetryBuilder.build(
            snapshot: snapshot,
            selectedDate: selectedDate,
            athleteMemory: athleteMemory,
            phone: phone.days[selectedDate]
        )
        let physiologyPrompt = buildSystemPrompt(
            snapshot: snapshot,
            selectedDate: selectedDate,
            telemetry: telemetry,
            phone: phone
        )
        let nutritionPrompt = nutrition.map { "\n\n" + $0.promptBlock } ?? ""
        let systemPrompt = physiologyPrompt + nutritionPrompt

        /// The answer of the local engine, after the reason why the AI service gave none.
        func localReply(banner: String? = nil) -> CoachMessage {
            let content = generateLocalReply(
                question: effectiveQuestion,
                snapshot: snapshot,
                selectedDate: selectedDate,
                telemetry: telemetry,
                phone: phone
            )
            return CoachMessage(
                role: .assistant,
                content: banner.map { $0 + "\n\n" + content } ?? content,
                providerUsed: Self.localProviderId,
                modelUsed: Self.localModelDisplayName
            )
        }

        func aiReply(_ responseText: String, provider: String, model: String) -> CoachMessage {
            let answer = CoachActionParser.split(responseText)
            // Without an account there is nothing to change.
            let proposals = nutrition == nil ? [] : answer.actions.map { CoachProposal(action: $0) }
            return CoachMessage(
                role: .assistant,
                content: answer.text.isEmpty && !proposals.isEmpty ? coreText("Voici ma proposition.") : answer.text,
                providerUsed: provider,
                modelUsed: model,
                proposals: proposals.isEmpty ? nil : proposals
            )
        }

        if let server {
            let turns = Self.normalizeHistory(history, currentQuestion: effectiveQuestion)
                .map { CoachTurn(role: $0.role, content: CoachTurn.cut($0.content, to: CoachTurn.contentLimit)) }
                + [CoachTurn(role: .user, content: CoachTurn.cut(effectiveQuestion, to: CoachTurn.contentLimit))]
            // When too long, the measurements are cut, not the instructions about proposals at the end.
            let room = CoachTurn.instructionsLimit - nutritionPrompt.unicodeScalars.count
            let instructions = CoachTurn.cut(
                CoachTurn.cut(physiologyPrompt, to: room) + nutritionPrompt, to: CoachTurn.instructionsLimit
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
            let responseText: String
            switch resolvedProvider {
            case .anthropic:
                responseText = try await callAnthropic(
                    apiKey: trimmedKey,
                    model: activeModel,
                    systemPrompt: systemPrompt,
                    priorTurns: normalizedTurns,
                    userMessage: effectiveQuestion
                )
            case .openai, .auto:
                responseText = try await callOpenAI(
                    apiKey: trimmedKey,
                    model: activeModel,
                    systemPrompt: systemPrompt,
                    priorTurns: normalizedTurns,
                    userMessage: effectiveQuestion
                )
            case .gemini:
                responseText = try await callGemini(
                    apiKey: trimmedKey,
                    model: activeModel,
                    systemPrompt: systemPrompt,
                    priorTurns: normalizedTurns,
                    userMessage: effectiveQuestion
                )
            case .openrouter:
                responseText = try await callOpenRouter(
                    apiKey: trimmedKey,
                    model: activeModel,
                    systemPrompt: systemPrompt,
                    priorTurns: normalizedTurns,
                    userMessage: effectiveQuestion
                )
            }

            return aiReply(responseText, provider: resolvedProvider.rawValue, model: activeModel)
        } catch {
            return localReply(banner: coreText("_Note : API \(resolvedProvider.displayName) momentanément indisponible — réponse générée par le moteur physiologique local._"))
        }
    }

    // MARK: - Cloud REST API Implementations

    private enum CoachHTTPError: Error {
        case badURL
        case httpStatus(Int)
        case emptyReply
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
            let text = ([msg.content] + (msg.proposals ?? []).map(\.historyNote))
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
    }

    private func callAnthropic(
        apiKey: String,
        model: String,
        systemPrompt: String,
        priorTurns: [NormalizedTurn],
        userMessage: String
    ) async throws -> String {
        guard let url = URL(string: "https://api.anthropic.com/v1/messages") else {
            throw CoachHTTPError.badURL
        }

        var messages = priorTurns.map {
            AnthropicRequest.Message(role: $0.role == .user ? "user" : "assistant", content: $0.content)
        }
        messages.append(AnthropicRequest.Message(role: "user", content: userMessage))

        let payload = AnthropicRequest(
            model: model,
            max_tokens: 1024,
            system: systemPrompt,
            messages: messages
        )

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 35
        request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.httpBody = try JSONEncoder().encode(payload)

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw CoachHTTPError.httpStatus((response as? HTTPURLResponse)?.statusCode ?? -1)
        }

        let decoded = try JSONDecoder().decode(AnthropicResponse.self, from: data)
        let text = (decoded.content ?? [])
            .compactMap(\.text)
            .joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        guard !text.isEmpty else { throw CoachHTTPError.emptyReply }
        return text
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
        }
        let choices: [Choice]?
    }

    private func callOpenAI(
        apiKey: String,
        model: String,
        systemPrompt: String,
        priorTurns: [NormalizedTurn],
        userMessage: String
    ) async throws -> String {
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
    ) async throws -> String {
        try await callOpenAICompatible(
            endpoint: "https://openrouter.ai/api/v1/chat/completions",
            apiKey: apiKey,
            model: model,
            systemPrompt: systemPrompt,
            priorTurns: priorTurns,
            userMessage: userMessage,
            extraHeaders: [
                "HTTP-Referer": "https://github.com/youssef-aitelourf/noop-whoop",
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
    ) async throws -> String {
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
        request.timeoutInterval = 35
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        for (header, value) in extraHeaders {
            request.setValue(value, forHTTPHeaderField: header)
        }
        request.httpBody = try JSONEncoder().encode(payload)

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw CoachHTTPError.httpStatus((response as? HTTPURLResponse)?.statusCode ?? -1)
        }

        let decoded = try JSONDecoder().decode(OpenAIResponse.self, from: data)
        let text = decoded.choices?.first?.message.content?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !text.isEmpty else { throw CoachHTTPError.emptyReply }
        return text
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
            let temperature: Double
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
        }
        let candidates: [Candidate]?
    }

    private func callGemini(
        apiKey: String,
        model: String,
        systemPrompt: String,
        priorTurns: [NormalizedTurn],
        userMessage: String
    ) async throws -> String {
        let allowedModel = model.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? model
        var comps = URLComponents(string: "https://generativelanguage.googleapis.com/v1beta/models/\(allowedModel):generateContent")
        comps?.queryItems = [URLQueryItem(name: "key", value: apiKey)]
        guard let url = comps?.url else {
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
            generationConfig: GeminiRequest.GenerationConfig(temperature: 0.4, maxOutputTokens: 1024)
        )

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 35
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(payload)

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw CoachHTTPError.httpStatus((response as? HTTPURLResponse)?.statusCode ?? -1)
        }

        let decoded = try JSONDecoder().decode(GeminiResponse.self, from: data)
        let text = (decoded.candidates?.first?.content?.parts ?? [])
            .compactMap(\.text)
            .joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw CoachHTTPError.emptyReply }
        return text
    }

    // MARK: - Local Physiological Coach Engine

    private func generateLocalReply(
        question: String,
        snapshot: DashboardSnapshot,
        selectedDate: String,
        telemetry: CoachTelemetryContext,
        phone: CoachPhoneData
    ) -> String {
        let q = question
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "fr_FR"))
        let day = CoachTelemetryBuilder.selectedDay(snapshot: snapshot, selectedDate: selectedDate)
        let b = snapshot.baselines

        // The answers below are written for a day with all its WHOOP values.
        let isExample = snapshot.mode == .synthetic
        let hasRecovery = isExample || day.recovery?.score != nil
        let hasStrain = isExample || (hasRecovery && day.cycle?.score != nil)
        let hasSleep = isExample || (hasRecovery && day.sleep?.score != nil)
        let hasMonitor = isExample || snapshot.healthMonitor.count == 5
        func knownOnly() -> String {
            realDataReply(snapshot: snapshot, selectedDate: selectedDate, telemetry: telemetry, phone: phone)
        }

        let recScore = Int((day.recovery?.score?.recoveryScore ?? b.avgRecovery).rounded())
        let hrv = day.recovery?.score?.hrvRmssdMilli ?? b.avgHrv
        let rhr = Int((day.recovery?.score?.restingHeartRate ?? b.avgRhr).rounded())
        let strain = day.cycle?.score?.strain ?? 0.0
        let hrvDelta = hrv - b.avgHrv
        let rhrDelta = Double(rhr) - b.avgRhr
        let hrvSign = hrvDelta >= 0 ? "+" : ""
        let rhrSign = rhrDelta >= 0 ? "+" : ""

        let recent7 = Array(snapshot.days.suffix(7))
        let avgHrv7 = Self.mean(recent7.compactMap { $0.recovery?.score?.hrvRmssdMilli }, fallback: b.avgHrv)
        let avgRhr7 = Self.mean(recent7.compactMap { $0.recovery?.score?.restingHeartRate }, fallback: b.avgRhr)

        // English words are added only in English, so that French questions keep their meaning.
        let english = AppLanguage.current == .english
        func mentions(_ french: [String], _ added: [String]) -> Bool {
            (french + (english ? added : [])).contains { q.contains($0) }
        }
        let asksSleep = mentions(
            ["sommeil", "dormir", "coucher", "nuit", "dette", "sieste", "rem", "sws"],
            ["sleep", "bed", "night", "nap"]
        )
        let asksTraining = mentions(
            ["strain", "entrain", "seance", "sport", "cour", "muscu", "hiit", "padel", "velo", "intensite"],
            ["train", "workout", "session", "running", "lift", "bike", "intensity"]
        )
        let asksHrvOrOverreach = mentions(
            ["vfc", "hrv", "rhr", "repos", "surentrain", "fatigue", "sante", "temperature", "spo2"],
            ["resting", "overtrain", "health", "tired"]
        )
        let asksHabits = mentions(
            ["journal", "habitude", "alcool", "cafe", "magnesium", "sauna", "hydrat", "impact", "stress"],
            ["habit", "alcohol", "coffee", "caffeine"]
        )

        if asksSleep {
            guard hasSleep else { return knownOnly() }
            return buildLocalSleepAdvice(day: day, baselines: b, recScore: recScore, telemetry: telemetry)
        }
        if asksHabits, Self.hasJournalData(snapshot), hasRecovery {
            return buildLocalHabitAdvice(day: day, snapshot: snapshot, recScore: recScore, telemetry: telemetry)
        }
        if asksHrvOrOverreach {
            guard hasStrain, hasMonitor else { return knownOnly() }
            return buildLocalAutonomicAdvice(
                day: day,
                snapshot: snapshot,
                recScore: recScore,
                hrv: hrv,
                rhr: rhr,
                avgHrv7: avgHrv7,
                avgRhr7: avgRhr7,
                telemetry: telemetry
            )
        }
        if asksTraining {
            // Its heart rate zones need a maximum heart rate.
            guard hasStrain, snapshot.bodyMeasurement.maxHeartRate > 0 else { return knownOnly() }
            return buildLocalTrainingAdvice(
                day: day,
                baselines: b,
                maxHR: snapshot.bodyMeasurement.maxHeartRate,
                recScore: recScore,
                hrv: hrv,
                hrvSign: hrvSign,
                hrvDelta: hrvDelta,
                strain: strain,
                telemetry: telemetry
            )
        }

        // Comprehensive daily physiological briefing
        guard hasStrain, hasSleep, hasMonitor else { return knownOnly() }
        let flaggedMetrics = snapshot.healthMonitor.filter { $0.status != .optimal }
        let healthSummary: String
        if (telemetry.illnessRiskLevel ?? .low) != .low {
            let triggerList = telemetry.illnessTriggers.joined(separator: ", ")
            healthSummary = coreText("Alerte **Risque Biologique \((telemetry.illnessRiskLevel ?? .low).label)** : \(triggerList) — privilégie l'assimilation, l'hydratation et réduis l'intensité.")
        } else if flaggedMetrics.isEmpty {
            healthSummary = coreText("Tes **5 biomarqueurs Health Monitor** (FC repos, VFC, fréquence respiratoire, SpO2, température cutanée) sont dans ta norme à 30 jours (risque maladie : *\((telemetry.illnessRiskLevel ?? .low).label)*).")
        } else {
            let names = flaggedMetrics.map { "\($0.shortName) (\($0.value) \($0.unit))" }.joined(separator: ", ")
            healthSummary = coreText("Attention sur le **Health Monitor** : \(names) s'écarte de ta baseline — privilégie l'assimilation et l'hydratation.")
        }

        let bestPositive = snapshot.habitImpacts
            .filter { ($0.deltaRecovery ?? 0) > 0 }
            .max(by: { ($0.deltaRecovery ?? 0) < ($1.deltaRecovery ?? 0) })
        let habitTip: String
        if let best = bestPositive, let delta = best.deltaRecovery {
            habitTip = coreText("Levier n°1 de ton Journal : **\(best.label)** est associé à **+\(String(format: "%.1f", delta))% de Recovery** le lendemain.")
        } else if !Self.hasJournalData(snapshot) {
            habitTip = ""
        } else {
            habitTip = coreText("Continue à renseigner ton Journal chaque soir pour affiner tes corrélations personnelles.")
        }

        let cvStr = telemetry.hrvCV7dPct.map { String(format: "%.1f%%", $0) } ?? "N/A"
        let memorySummary = formatLocalMemorySection(telemetry.athleteMemory)

        return coreText("""
        ### Bilan physiologique du \(day.date) — \(snapshot.profile.firstName)

        - **Recovery : \(String(recScore))% (\(day.recoveryZone.label))** — VFC à **\(String(format: "%.1f", hrv)) ms** (\(hrvSign)\(String(format: "%.1f", hrvDelta)) ms vs baseline 30j de \(String(format: "%.1f", b.avgHrv)) ms) | **HRV CV 7j : \(cvStr)** | FC repos à **\(String(rhr)) bpm** (\(rhrSign)\(String(format: "%.1f", rhrDelta)) bpm vs \(String(format: "%.1f", b.avgRhr)) bpm).
        - **Strain & Charge (Gabbett/Foster)** : Strain actuel à **\(String(format: "%.1f", strain))** (cible **\(String(format: "%.1f", day.strainTarget.min))–\(String(format: "%.1f", day.strainTarget.max))** — *\(day.strainTarget.label)*) | **ACWR : \(Self.figure(telemetry.acwr))** | **Monotonie 7j : \(Self.figure(telemetry.monotonyIndex7d))**.
        - **Sommeil** : **\(Self.formatHoursMinutes(milli: day.sleepDurationMilli))** dormi pour **\(Self.formatHoursMinutes(milli: day.sleepNeededMilli))** requis (dette actuelle : **\(Self.formatHoursMinutes(milli: day.sleepDebtMilli))**).

        \(healthSummary)\(memorySummary)

        **Plan d'action aujourd'hui :**
        1. \(trainingActionLine(zone: day.recoveryZone, target: day.strainTarget, currentStrain: strain))
        2. Viser au moins **\(Self.formatHoursMinutes(milli: max(27_000_000, day.sleepNeededMilli)))** au lit ce soir pour résorber la dette de sommeil.\(habitTip.isEmpty ? "" : "\n3. \(habitTip)")
        """)
    }

    private func buildLocalTrainingAdvice(
        day: DaySummary,
        baselines: BaselineMetrics,
        maxHR: Int,
        recScore: Int,
        hrv: Double,
        hrvSign: String,
        hrvDelta: Double,
        strain: Double,
        telemetry: CoachTelemetryContext
    ) -> String {
        let z2Low = Int((Double(maxHR) * 0.63).rounded())
        let z2High = Int((Double(maxHR) * 0.74).rounded())
        let z4Low = Int((Double(maxHR) * 0.82).rounded())
        let z4High = Int((Double(maxHR) * 0.91).rounded())

        let prescription: String
        switch day.recoveryZone {
        case .green:
            prescription = coreText("""
            Ton système autonome est prêt à encaisser de l'intensité : tu peux programmer une séance clé (intervalles VO2max / HIIT en **Zone 4–5 à \(String(z4Low))–\(String(z4High)) bpm**, Padel soutenu ou séance force lourde) afin d'atteindre un Strain total entre **\(String(format: "%.1f", day.strainTarget.min)) et \(String(format: "%.1f", day.strainTarget.max))**.
            """)
        case .yellow:
            prescription = coreText("""
            Ta disponibilité nerveuse est intermédiaire : privilégie l'endurance fondamentale (**Zone 2 à \(String(z2Low))–\(String(z2High)) bpm**) ou une séance technique/musculation contrôlée sans aller à l'échec, pour stabiliser ton Strain dans la cible **\(String(format: "%.1f", day.strainTarget.min))–\(String(format: "%.1f", day.strainTarget.max))**.
            """)
        case .red:
            prescription = coreText("""
            Signal clair de surcharge ou de récupération incomplète : évite tout travail haute intensité (Z4–Z5). Opte pour **30–40 min de marche active, mobilité, yoga ou sauna** sous **\(String(z2Low)) bpm** afin de rester sous **\(String(format: "%.1f", day.strainTarget.max)) de Strain**.
            """)
        }

        let remainingStrain = max(0.0, day.strainTarget.max - strain)
        let acwrStatus: String
        if (telemetry.acwr ?? 1) > 1.5 {
            acwrStatus = coreText("zone de surcharge (> 1.50 — réduis le volume)")
        } else if (telemetry.acwr ?? 1) < 0.8 {
            acwrStatus = coreText("sous-charge (< 0.80 — marge de progression)")
        } else {
            acwrStatus = coreText("sweet spot (0.80–1.30)")
        }
        let monotonyNote = (telemetry.monotonyIndex7d ?? 0) > 2.0
            ? coreText(" (alerte monotonie > 2.0 : varie l'intensité)")
            : ""
        let illnessWarning = (telemetry.illnessRiskLevel ?? .low) == .low
            ? ""
            : "\n" + coreText("- **Vigilance Biométrique (\((telemetry.illnessRiskLevel ?? .low).label))** : \(telemetry.illnessTriggers.joined(separator: ", "))")
        let memorySummary = formatLocalMemorySection(telemetry.athleteMemory)

        return coreText("""
        ### Prescription Entraînement & Strain (\(day.date))

        Avec une **Recovery à \(String(recScore))% (\(day.recoveryZone.label))** et une **VFC de \(String(format: "%.1f", hrv)) ms** (\(hrvSign)\(String(format: "%.1f", hrvDelta)) ms vs ta moyenne 30j de \(String(format: "%.1f", baselines.avgHrv)) ms) :

        - **Cible Strain du jour** : **\(String(format: "%.1f", day.strainTarget.min))–\(String(format: "%.1f", day.strainTarget.max))** (*\(day.strainTarget.label)*)
        - **Strain déjà accumulé** : **\(String(format: "%.1f", strain))** (marge restante avant plafond : **\(String(format: "%.1f", remainingStrain))**)
        - **Charge & Polarisation 7j** : **ACWR \(Self.figure(telemetry.acwr))** (*\(acwrStatus)*) | **Monotonie \(Self.figure(telemetry.monotonyIndex7d))**\(monotonyNote) | **Z1+Z2 : \(String(format: "%.0f%%", telemetry.zoneDistribution7d?.polarizedLowIntensityPct ?? 0))**\(illnessWarning)

        \(prescription)\(memorySummary)
        """)
    }

    private func buildLocalSleepAdvice(
        day: DaySummary,
        baselines: BaselineMetrics,
        recScore: Int,
        telemetry: CoachTelemetryContext
    ) -> String {
        let perf = Int((day.sleep?.score?.sleepPerformancePercentage ?? baselines.avgSleepPerformance).rounded())
        let eff = day.sleep?.score?.sleepEfficiencyPercentage ?? 88.0
        let swsMilli = day.sleep?.score?.stageSummary.totalSlowWaveSleepTimeMilli ?? 0
        let remMilli = day.sleep?.score?.stageSummary.totalRemSleepTimeMilli ?? 0
        let restorativeMilli = swsMilli + remMilli
        let restorativePct = day.sleepDurationMilli > 0
            ? Int(((Double(restorativeMilli) / Double(day.sleepDurationMilli)) * 100.0).rounded())
            : 0

        let wakeTargetMinutes = 7 * 60 // 07:00 target wake
        let inBedNeededMinutes = Int((Double(max(27_360_000, day.sleepNeededMilli)) / 60_000.0 / max(0.82, eff / 100.0)).rounded())
        var bedtimeMinutes = wakeTargetMinutes - inBedNeededMinutes
        if bedtimeMinutes < 0 { bedtimeMinutes += 24 * 60 }
        let bedH = (bedtimeMinutes / 60) % 24
        let bedM = bedtimeMinutes % 60
        let bedtimeStr = String(format: AppLanguage.current == .french ? "%02dh%02d" : "%02d:%02d", bedH, bedM)
        let driftStr = telemetry.circadianMidpointDriftMin.map { String(format: "%.0f min", $0) } ?? "N/A"
        let memorySummary = formatLocalMemorySection(telemetry.athleteMemory)

        return coreText("""
        ### Analyse Sommeil & Heure de coucher (\(day.date))

        - **Durée effective** : **\(Self.formatHoursMinutes(milli: day.sleepDurationMilli))** sur **\(Self.formatHoursMinutes(milli: day.sleepNeededMilli))** requis (**Performance \(String(perf))%**, efficacité **\(String(format: "%.1f%%", eff))**)
        - **Sommeil réparateur (SWS + REM)** : **\(Self.formatHoursMinutes(milli: restorativeMilli))** soit **\(String(restorativePct))%** de ta nuit (SWS profond \(String(swsMilli / 60_000)) min + REM \(String(remMilli / 60_000)) min)
        - **Dette & Régularité circadienne** : Dette **\(Self.formatHoursMinutes(milli: day.sleepDebtMilli))** | Dérive médiane 7j : **\(driftStr)** (moyenne 30j : \(String(format: "%.2f h", baselines.avgSleepHours))/nuit)

        **Protocole pour cette nuit (Recovery actuelle \(String(recScore))%) :**
        1. **Extinction des feux conseillée vers \(bedtimeStr)** (pour un réveil à 07h00 en couvrant ton besoin + efficacité au lit).
        2. Coupe la caféine après 15h et évite tout repas lourd dans les 2h précédant le coucher pour maximiser ton premier cycle de **sommeil profond (SWS)**.
        3. Si ta dette dépasse 45 min, une **sieste flash de 20–30 min avant 15h30** réduira ton besoin nocturne sans décaler l'endormissement.\(memorySummary)
        """)
    }

    private func buildLocalAutonomicAdvice(
        day: DaySummary,
        snapshot: DashboardSnapshot,
        recScore: Int,
        hrv: Double,
        rhr: Int,
        avgHrv7: Double,
        avgRhr7: Double,
        telemetry: CoachTelemetryContext
    ) -> String {
        let b = snapshot.baselines
        let hrv7Diff = avgHrv7 - b.avgHrv
        let rhr7Diff = avgRhr7 - b.avgRhr
        let highCV = (telemetry.hrvCV7dPct ?? 0) > 8.0
        let overreachingSignal = (hrv7Diff < -5.0 && rhr7Diff > 2.0)
            || highCV
            || (telemetry.illnessRiskLevel ?? .low) != .low
            || snapshot.healthMonitor.contains(where: { $0.status != .optimal })

        let cvStr = telemetry.hrvCV7dPct.map { String(format: "%.1f%%", $0) } ?? "N/A"
        let hrvZStr = telemetry.hrvZScore.map { String(format: "%+.2f", $0) } ?? "N/A"

        let verdict: String
        if (telemetry.illnessRiskLevel ?? .low) != .low {
            verdict = coreText("Alerte **Risque Biologique \((telemetry.illnessRiskLevel ?? .low).label)** (\(telemetry.illnessTriggers.joined(separator: ", "))) : privilégie le repos complet, l'hydratation et surveille tes symptômes pendant 48h.")
        } else if overreachingSignal {
            verdict = coreText("Tendance de **fatigue autonome / surmenage** détectée (HRV CV 7j : \(cvStr), ACWR : \(Self.figure(telemetry.acwr))) : programme 48 à 72h d'allègement (Strain < 10) avec sommeil prioritaire.")
        } else {
            verdict = coreText("Bonne **homéostasie autonome** : ta balance parasympathique 7j (HRV CV \(cvStr), z-score \(hrvZStr)) et ton ACWR (\(Self.figure(telemetry.acwr))) sont alignés avec ta baseline.")
        }

        let monitorLines = snapshot.healthMonitor.map { m in
            let sign = m.delta >= 0 ? "+" : ""
            return coreText("- **\(m.shortName)** : \(String(m.value)) \(m.unit) (\(sign)\(String(m.delta)) vs \(String(m.baseline)) \(m.unit)) — *\(m.status.label)*")
        }.joined(separator: "\n")
        let memorySummary = formatLocalMemorySection(telemetry.athleteMemory)

        return coreText("""
        ### Analyse VFC, FC Repos & Health Monitor

        - **Aujourd'hui (\(day.date))** : Recovery **\(String(recScore))%**, VFC **\(String(format: "%.1f", hrv)) ms** (z-score **\(hrvZStr)**), FC repos **\(String(rhr)) bpm**
        - **Tendance 7j vs 30j** : VFC **\(String(format: "%.1f", avgHrv7)) ms** (30j : \(String(format: "%.1f", b.avgHrv)) ms) | **HRV CV 7j : \(cvStr)** | FC repos **\(String(format: "%.1f", avgRhr7)) bpm** (30j : \(String(format: "%.1f", b.avgRhr)) bpm) | **ACWR : \(Self.figure(telemetry.acwr))**

        \(monitorLines)

        **Diagnostic :** \(verdict)\(memorySummary)
        """)
    }

    private func buildLocalHabitAdvice(
        day: DaySummary,
        snapshot: DashboardSnapshot,
        recScore: Int,
        telemetry: CoachTelemetryContext
    ) -> String {
        let positives = snapshot.habitImpacts
            .filter { ($0.deltaRecovery ?? 0) > 0 }
            .sorted { ($0.deltaRecovery ?? 0) > ($1.deltaRecovery ?? 0) }
            .prefix(3)

        let negatives = snapshot.habitImpacts
            .filter { ($0.deltaRecovery ?? 0) < 0 }
            .sorted { ($0.deltaRecovery ?? 0) < ($1.deltaRecovery ?? 0) }
            .prefix(3)

        let posBlock = positives.isEmpty
            ? coreText("- Continue de logger tes habitudes positives (au moins 2 occurrences requises).")
            : positives.map {
                coreText("- **\($0.label)** : **+\(String(format: "%.1f", $0.deltaRecovery ?? 0))% Recovery** et **+\(String(format: "%.1f", $0.deltaHrv ?? 0)) ms VFC** (\(String($0.occurrences)) jours)")
            }.joined(separator: "\n")

        let negBlock = negatives.isEmpty
            ? coreText("- Aucun facteur pénalisant significatif isolé pour l'instant.")
            : negatives.map {
                coreText("- **\($0.label)** : **\(String(format: "%.1f", $0.deltaRecovery ?? 0))% Recovery** et **\(String(format: "%.1f", $0.deltaHrv ?? 0)) ms VFC** (\(String($0.occurrences)) jours)")
            }.joined(separator: "\n")

        let memorySummary = formatLocalMemorySection(telemetry.athleteMemory)

        return coreText("""
        ### Analyse d'Impact de ton Journal (Recovery actuelle : \(String(recScore))%)

        Voici les facteurs qui influencent le plus ta récupération à **J+1** sur les 30 derniers jours :

        **Accélérateurs de récupération :**
        \(posBlock)

        **Freins physiologiques mesurés :**
        \(negBlock)

        **Conseil du soir :** empile tes 2 meilleurs leviers positifs et élimine ton frein principal ce soir pour maximiser ton rebond de VFC demain matin.\(memorySummary)
        """)
    }

    func formatLocalMemorySection(_ memory: [CoachMemoryItem]) -> String {
        guard !memory.isEmpty else { return "" }
        let lines = memory.prefix(4).map { coreText("- **\($0.category.label)** : \($0.content)") }.joined(separator: "\n")
        return "\n\n" + coreText("**Mémoire athlète prise en compte :**") + "\n\(lines)"
    }

    func trainingActionLine(
        zone: RecoveryZone,
        target: StrainTarget,
        currentStrain: Double?
    ) -> String {
        guard let currentStrain else {
            return coreText("Cible de Strain du jour : **\(String(format: "%.1f", target.min))–\(String(format: "%.1f", target.max))**.")
        }
        switch zone {
        case .green:
            return coreText("Feu vert pour une séance exigeante afin de viser **\(String(format: "%.1f", target.min))–\(String(format: "%.1f", target.max))** de Strain (actuel : \(String(format: "%.1f", currentStrain))).")
        case .yellow:
            return coreText("Séance maîtrisée en endurance ou technique pour rester dans **\(String(format: "%.1f", target.min))–\(String(format: "%.1f", target.max))** de Strain (actuel : \(String(format: "%.1f", currentStrain))).")
        case .red:
            return coreText("Journée de régénération active : plafonne ton Strain sous **\(String(format: "%.1f", target.max))** (actuel : \(String(format: "%.1f", currentStrain))).")
        }
    }

    // MARK: - Formatting Helpers

    private static func hasJournalData(_ snapshot: DashboardSnapshot) -> Bool {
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

    private static func mean(_ values: [Double], fallback: Double) -> Double {
        guard !values.isEmpty else { return fallback }
        return values.reduce(0.0, +) / Double(values.count)
    }
}
