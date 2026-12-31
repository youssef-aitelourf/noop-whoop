import Foundation

/// An answer of the local engine, with the same rules as the AI: a first line, at most two sentences, visuals.
struct CoachLocalAnswer {
    let headline: String
    var sentences: [String] = []
    var requests: [CoachVisualRequest] = []

    var text: String {
        sentences.isEmpty ? headline : headline + "\n\n" + sentences.prefix(2).joined(separator: " ")
    }
}

extension NoopCoachService {
    func localAnswer(
        question: String,
        snapshot: DashboardSnapshot,
        selectedDate: String,
        telemetry: CoachTelemetryContext,
        phone: CoachPhoneData,
        visualData: CoachVisualData,
        today: String = LocalDay.today
    ) -> CoachLocalAnswer {
        let q = question
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "fr_FR"))
        let hasTodayData = snapshot.days.contains(where: { $0.date == today })
            || phone.steps[today] != nil
            || phone.days[today] != nil
        let effectiveDate = (selectedDate != today && Self.asksAboutToday(question) && hasTodayData)
            ? today
            : selectedDate
        let day = CoachTelemetryBuilder.selectedDay(snapshot: snapshot, selectedDate: effectiveDate)

        // The answers below are written for a day with all its WHOOP values.
        let isExample = snapshot.mode == .synthetic
        let hasRecovery = isExample || day.recovery?.score != nil
        let hasStrain = isExample || (hasRecovery && day.cycle?.score != nil)
        let hasSleep = isExample || (hasRecovery && day.sleep?.score != nil)
        let hasMonitor = isExample || snapshot.healthMonitor.count == 5
        func knownOnly() -> CoachLocalAnswer {
            realDataReply(
                snapshot: snapshot, selectedDate: effectiveDate, telemetry: telemetry, phone: phone,
                visualData: visualData, today: today
            )
        }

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
            return localSleepAnswer(day: day)
        }
        if asksHabits, Self.hasJournalData(snapshot), hasRecovery {
            return localHabitAnswer(snapshot: snapshot)
        }
        if asksHrvOrOverreach {
            guard hasStrain, hasMonitor else { return knownOnly() }
            return localAutonomicAnswer(snapshot: snapshot, telemetry: telemetry)
        }
        if asksTraining {
            // Its heart rate zones need a maximum heart rate.
            guard hasStrain, snapshot.bodyMeasurement.maxHeartRate > 0 else { return knownOnly() }
            return localTrainingAnswer(
                day: day, maxHR: snapshot.bodyMeasurement.maxHeartRate, telemetry: telemetry, visualData: visualData
            )
        }
        guard hasStrain, hasSleep, hasMonitor else { return knownOnly() }
        return localDailyAnswer(day: day, snapshot: snapshot, telemetry: telemetry)
    }

    private func localDailyAnswer(
        day: DaySummary, snapshot: DashboardSnapshot, telemetry: CoachTelemetryContext
    ) -> CoachLocalAnswer {
        let bedtime = coreText("Ce soir, vise \(Self.formatHoursMinutes(milli: min(32_400_000, max(27_000_000, day.sleepNeededMilli)))) au lit.")
        let requests: [CoachVisualRequest] = [
            .figures([.recovery, .sleep, .strain]), .trend([.recovery], days: 7),
        ]
        if Self.isAtRisk(telemetry) {
            return CoachLocalAnswer(
                headline: coreText("Repos aujourd'hui : ton corps montre des signes anormaux."),
                sentences: [coreText("Surveille tes symptômes pendant 48 h."), bedtime],
                requests: [.figures([.respiratory, .skinTemperature, .spo2, .rhr]), .trend([.recovery], days: 7)]
            )
        }
        let headline: String
        let action: String
        if Self.isOverloaded(telemetry) {
            headline = coreText("Allège : tu as beaucoup forcé ces jours-ci.")
            action = coreText("Garde une séance courte et facile.")
        } else {
            headline = Self.zoneHeadline(day.recoveryZone)
            action = Self.zoneAction(day.recoveryZone)
        }
        let flagged = Self.flaggedNames(snapshot)
        let second = flagged.isEmpty ? bedtime : coreText("À surveiller : \(flagged), hors de ta normale.")
        return CoachLocalAnswer(headline: headline, sentences: [action, second], requests: requests)
    }

    private func localTrainingAnswer(
        day: DaySummary, maxHR: Int, telemetry: CoachTelemetryContext, visualData: CoachVisualData
    ) -> CoachLocalAnswer {
        func beats(_ share: Double) -> String { String(Int((Double(maxHR) * share).rounded())) }
        let figures = CoachVisualRequest.figures([.recovery, .strain])
        if Self.isAtRisk(telemetry) {
            return CoachLocalAnswer(
                headline: coreText("Pas d'intensité : ton corps montre des signes anormaux."),
                sentences: [coreText("Repose-toi et surveille tes symptômes pendant 48 h.")],
                requests: [figures, .figures([.respiratory, .skinTemperature, .spo2, .rhr])]
            )
        }

        let warmUp = CoachPlanStep(label: coreText("Échauffement"), detail: coreText("10 min, tranquille"))
        let coolDown = CoachPlanStep(label: coreText("Retour au calme"), detail: coreText("5 à 10 min, très facile"))
        let endurance = [
            warmUp,
            CoachPlanStep(label: coreText("Endurance"), detail: coreText("30 à 45 min entre \(beats(0.63)) et \(beats(0.74)) bpm")),
            coolDown,
        ]
        let headline: String
        let steps: [CoachPlanStep]
        var sentences: [String] = []
        if day.recoveryZone == .red {
            headline = coreText("Séance très légère : ta récupération est basse.")
            steps = [
                CoachPlanStep(label: coreText("Marche active"), detail: coreText("30 à 40 min sous \(beats(0.63)) bpm")),
                CoachPlanStep(label: coreText("Mobilité"), detail: coreText("10 min, sans forcer")),
            ]
            sentences.append(coreText("Évite tout effort intense aujourd'hui."))
        } else if Self.isOverloaded(telemetry) {
            headline = coreText("Allège : tu as beaucoup forcé ces jours-ci.")
            steps = endurance
        } else if day.recoveryZone == .yellow {
            headline = coreText("Séance d'endurance aujourd'hui, sans forcer.")
            steps = endurance
        } else {
            headline = coreText("Feu vert pour une séance intense.")
            steps = [
                warmUp,
                CoachPlanStep(label: coreText("Intervalles"), detail: coreText("5 x 3 min entre \(beats(0.82)) et \(beats(0.91)) bpm")),
                CoachPlanStep(label: coreText("Récupération"), detail: coreText("2 min faciles entre chaque")),
                coolDown,
            ]
        }
        if let injury = Self.injuryLine(telemetry.athleteMemory) { sentences.append(injury) }
        // The strain figure already shows the target.
        if visualData.today(.strain) == nil {
            sentences.append(Self.targetLine(day.strainTarget))
        }
        if (telemetry.monotonyIndex7d ?? 0) > 2 { sentences.append(coreText("Change un peu de type de séance.")) }
        return CoachLocalAnswer(
            headline: headline, sentences: sentences,
            requests: [.plan(title: coreText("Séance du jour"), steps: steps), figures]
        )
    }

    private func localSleepAnswer(day: DaySummary) -> CoachLocalAnswer {
        let efficiency = day.sleep?.score?.sleepEfficiencyPercentage ?? 88
        let inBed = Int((Double(max(27_360_000, day.sleepNeededMilli)) / 60_000 / max(0.82, efficiency / 100)).rounded())
        // Never before 21:30: a sleep debt is not repaid in one night.
        let minutes = (31 * 60 - min(inBed, 9 * 60 + 30)) % (24 * 60)
        let bedtime = String(
            format: AppLanguage.current == .french ? "%02dh%02d" : "%02d:%02d", minutes / 60, minutes % 60
        )
        let debt = day.sleepDebtMilli > 45 * 60_000
            ? coreText("Tu as du sommeil en retard : une sieste de 20 min aide.")
            : coreText("Tu as peu de sommeil en retard.")
        return CoachLocalAnswer(
            headline: coreText("Couche-toi vers \(bedtime) pour te lever à 7 h."),
            sentences: [debt, coreText("Pas de café après 15 h.")],
            requests: [.figures([.sleep]), .trend([.sleep], days: 7)]
        )
    }

    private func localAutonomicAnswer(
        snapshot: DashboardSnapshot, telemetry: CoachTelemetryContext
    ) -> CoachLocalAnswer {
        let trend = CoachVisualRequest.trend([.hrv, .rhr], days: 14)
        if Self.isAtRisk(telemetry) {
            return CoachLocalAnswer(
                headline: coreText("Repos : ton corps montre des signes anormaux."),
                sentences: [coreText("Surveille tes symptômes pendant 48 h et bois assez.")],
                requests: [.figures([.respiratory, .skinTemperature, .spo2, .rhr]), trend]
            )
        }
        let baselines = snapshot.baselines
        let week = snapshot.days.suffix(7).compactMap { $0.recovery?.score }
        let hrvDrop = Self.mean(week.compactMap(\.hrvRmssdMilli), fallback: baselines.avgHrv) - baselines.avgHrv
        let rhrRise = Self.mean(week.map(\.restingHeartRate), fallback: baselines.avgRhr) - baselines.avgRhr
        let tired = (hrvDrop < -5 && rhrRise > 2) || (telemetry.hrvCV7dPct ?? 0) > 8 || Self.isOverloaded(telemetry)

        let flagged = Self.flaggedNames(snapshot)
        var sentences = [
            tired ? coreText("Allège pendant 2 à 3 jours et dors plus.") : coreText("Tu peux garder ton rythme."),
        ]
        if !flagged.isEmpty { sentences.append(coreText("À surveiller : \(flagged), hors de ta normale.")) }
        let headline: String
        if tired {
            headline = coreText("Tu montres des signes de fatigue.")
        } else if flagged.isEmpty {
            headline = coreText("Pas de signe de surmenage aujourd'hui.")
        } else {
            headline = coreText("Une mesure sort de ta normale.")
            sentences = [coreText("À surveiller : \(flagged), hors de ta normale."), coreText("Reste prudent à l'entraînement.")]
        }
        return CoachLocalAnswer(headline: headline, sentences: sentences, requests: [.figures([.hrv, .rhr]), trend])
    }

    private func localHabitAnswer(snapshot: DashboardSnapshot) -> CoachLocalAnswer {
        let impacts = snapshot.habitImpacts.filter { $0.deltaRecovery != nil }
        let best = impacts.filter { ($0.deltaRecovery ?? 0) > 0 }.max { ($0.deltaRecovery ?? 0) < ($1.deltaRecovery ?? 0) }
        let worst = impacts.filter { ($0.deltaRecovery ?? 0) < 0 }.min { ($0.deltaRecovery ?? 0) < ($1.deltaRecovery ?? 0) }
        let trend = [CoachVisualRequest.trend([.recovery], days: 14)]
        let limit = worst.map { coreText("À limiter : \($0.label).") }
        if let best {
            return CoachLocalAnswer(
                headline: coreText("Ce qui t'aide le plus : \(best.label)."),
                sentences: [limit].compactMap { $0 }, requests: trend
            )
        }
        if let limit { return CoachLocalAnswer(headline: limit, requests: trend) }
        return CoachLocalAnswer(
            headline: coreText("Ton journal ne dit encore rien de net."),
            sentences: [coreText("Note tes habitudes chaque soir.")], requests: trend
        )
    }

    // MARK: Shared wording

    static func isAtRisk(_ telemetry: CoachTelemetryContext) -> Bool {
        (telemetry.illnessRiskLevel ?? .low) != .low
    }

    static func isOverloaded(_ telemetry: CoachTelemetryContext) -> Bool {
        (telemetry.acwr ?? 1) > 1.5
    }

    static func zoneHeadline(_ zone: RecoveryZone) -> String {
        switch zone {
        case .green: coreText("Feu vert pour une grosse journée.")
        case .yellow: coreText("Journée modérée : ta récupération est moyenne.")
        case .red: coreText("Journée calme : ta récupération est basse.")
        }
    }

    static func zoneAction(_ zone: RecoveryZone) -> String {
        switch zone {
        case .green: coreText("Fais ta séance la plus dure aujourd'hui.")
        case .yellow: coreText("Reste en endurance, tu dois pouvoir parler.")
        case .red: coreText("Marche ou bouge doucement, sans forcer.")
        }
    }

    static func targetLine(_ target: StrainTarget) -> String {
        coreText("Vise un strain entre \(String(format: "%.1f", target.min)) et \(String(format: "%.1f", target.max)).")
    }

    static func injuryLine(_ memory: [CoachMemoryItem]) -> String? {
        guard let injury = memory.first(where: { $0.category == .injury }) else { return nil }
        let note = injury.content.prefix(80).trimmingCharacters(in: CharacterSet(charactersIn: " ."))
        return coreText("Attention : \(note).")
    }

    private static func flaggedNames(_ snapshot: DashboardSnapshot) -> String {
        snapshot.healthMonitor.filter { $0.status != .optimal }.map(\.shortName).joined(separator: ", ")
    }
}
