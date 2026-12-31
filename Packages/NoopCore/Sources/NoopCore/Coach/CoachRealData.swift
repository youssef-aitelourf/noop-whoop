import Foundation

/// The coach with My data: every line comes from a measure that exists, with its source. The examples keep
/// their own prompt, which can count on every value being there.
extension NoopCoachService {
    func realDataPrompt(
        snapshot: DashboardSnapshot,
        selectedDate: String,
        telemetry: CoachTelemetryContext,
        phone: CoachPhoneData,
        today: String = LocalDay.today
    ) -> String {
        let day = CoachTelemetryBuilder.selectedDay(snapshot: snapshot, selectedDate: selectedDate)
        var blocks = [
            coreText("""
            Tu es un coach de performance physiologique et de récupération.
            Réponds en français naturel, précis, athlétique et directement exploitable.
            Seules les données ci-dessous existent. Tout le reste est inconnu : ne le devine pas, ne le remplace pas par une moyenne et dis qu'il manque. La recovery et le strain ne viennent que du bracelet WHOOP. La VFC d'Apple Santé (SDNN) ne se compare jamais à celle de WHOOP (RMSSD).
            """)
        ]

        var profile: [String] = []
        let name = "\(snapshot.profile.firstName) \(snapshot.profile.lastName)".trimmingCharacters(in: .whitespaces)
        if !name.isEmpty { profile.append(coreText("Athlète : \(name)")) }
        let body = snapshot.bodyMeasurement
        if body.heightMeter > 0 { profile.append(coreText("Taille : \(String(format: "%.2f", body.heightMeter)) m")) }
        if body.maxHeartRate > 0 { profile.append(coreText("FC max : \(String(body.maxHeartRate)) bpm")) }
        if let weight = phone.weights.last(where: { $0.date <= day.date }) {
            profile.append(coreText("Poids : \(String(format: "%.1f", weight.kilograms)) kg (saisi le \(weight.date))"))
        }
        append(&blocks, coreText("=== PROFIL ==="), profile)

        var measures = whoopLines(snapshot: snapshot, day: day)
        measures += healthLines(day: day, phone: phone)
        if measures.isEmpty { measures = [coreText("Aucune mesure pour ce jour.")] }
        let isEn = AppLanguage.current == .english
        let selectedHeader = day.date == today
            ? (isEn ? "=== TODAY (\(day.date)) ===" : "=== AUJOURD'HUI (\(day.date)) ===")
            : (isEn ? "=== SELECTED DAY (\(day.date)) ===" : "=== JOURNÉE SÉLECTIONNÉE (\(day.date)) ===")
        append(&blocks, selectedHeader, measures)

        // When browsing a past day, still give the coach today's live measurements so questions about "aujourd'hui"
        // never hallucinate missing steps, recovery, or strain.
        if day.date != today {
            let todaySummary = snapshot.days.first(where: { $0.date == today })
                ?? NoopAnalyticsEngine.emptyDay(date: today)
            var todayMeasures = whoopLines(snapshot: snapshot, day: todaySummary)
            todayMeasures += healthLines(day: todaySummary, phone: phone)
            if !todayMeasures.isEmpty {
                let todayHeader = isEn ? "=== TODAY (\(today)) ===" : "=== AUJOURD'HUI (\(today)) ==="
                append(&blocks, todayHeader, todayMeasures)
            }
        }

        append(&blocks, coreText("=== TÉLÉMÉTRIE ==="), telemetryLines(telemetry))
        append(&blocks, coreText("=== TENDANCES SUR 7 JOURS ==="), trendLines(snapshot: snapshot, date: day.date, phone: phone))

        if let entry = day.journal {
            let checked = NoopHabits.definitions.filter { entry.habits[$0.key] == true }.map(\.label)
            let list = checked.isEmpty ? coreText("Aucune habitude cochée") : checked.joined(separator: ", ")
            let note = entry.notes.isEmpty ? "" : coreText(" | Note : \"\(entry.notes)\"")
            blocks.append(coreText("Journal du jour : \(list + note)"))
        }
        let impacts = snapshot.habitImpacts.filter { $0.deltaRecovery != nil }.prefix(6).map { impact -> String in
            let recovery = String(format: "%+.1f", impact.deltaRecovery ?? 0)
            guard let hrv = impact.deltaHrv else {
                return coreText("- \(impact.label) (\(String(impact.occurrences))x) : \(recovery)% Recovery")
            }
            return coreText("- \(impact.label) (\(String(impact.occurrences))x) : \(recovery)% Recovery, \(String(format: "%+.1f", hrv)) ms VFC")
        }
        append(&blocks, coreText("=== IMPACTS MESURÉS DU JOURNAL (CORRÉLATIONS J+1) ==="), Array(impacts))

        append(
            &blocks, coreText("=== MÉMOIRE ATHLÈTE (OBJECTIFS, BLESSURES, PRÉFÉRENCES) ==="),
            telemetry.athleteMemory.map { "- [\($0.category.label)] \($0.content)" }
        )
        return blocks.joined(separator: "\n\n")
    }

    /// The local engine when something its full answers need is missing: what is known, and nothing more.
    func realDataReply(
        snapshot: DashboardSnapshot,
        selectedDate: String,
        telemetry: CoachTelemetryContext,
        phone: CoachPhoneData,
        visualData: CoachVisualData,
        today: String = LocalDay.today
    ) -> CoachLocalAnswer {
        let day = CoachTelemetryBuilder.selectedDay(snapshot: snapshot, selectedDate: selectedDate)
        let hasMeasures = !(whoopLines(snapshot: snapshot, day: day) + healthLines(day: day, phone: phone)).isEmpty
            || phone.weights.contains { $0.date <= day.date }
        let atRisk = Self.isAtRisk(telemetry)
        let riskLine = coreText("Surveille tes symptômes pendant 48 h.")

        guard hasMeasures else {
            return CoachLocalAnswer(
                headline: coreText("Je n'ai aucune mesure pour ce jour."),
                sentences: [coreText("La recovery et le strain viennent du bracelet WHOOP.")]
            )
        }
        let visualsMatchDay = (visualData.date == nil || visualData.date == day.date)
        let requests: [CoachVisualRequest] = visualsMatchDay
            ? [.figures([.recovery, .strain, .sleep, .rhr]), .figures([.hrv, .steps, .weight])]
            : []
        guard day.recovery?.score != nil else {
            return CoachLocalAnswer(
                headline: atRisk
                    ? coreText("Repos : ton corps montre des signes anormaux.")
                    : coreText("Il me manque ta recovery pour te conseiller."),
                sentences: [atRisk ? riskLine : coreText("Elle vient du bracelet WHOOP : je ne l'invente pas.")],
                requests: requests
            )
        }
        var sentences = [atRisk ? riskLine : Self.zoneAction(day.recoveryZone)]
        if let injury = Self.injuryLine(telemetry.athleteMemory) {
            sentences.append(injury)
        } else if !atRisk, (visualsMatchDay ? visualData.today(.strain) == nil : day.cycle?.score?.strain == nil) {
            sentences.append(Self.targetLine(day.strainTarget))
        } else {
            sentences.append(coreText("Des mesures manquent : je ne les invente pas."))
        }
        let riskHeadline = day.date == today
            ? coreText("Repos aujourd'hui : ton corps montre des signes anormaux.")
            : coreText("Repos : ton corps montre des signes anormaux.")
        return CoachLocalAnswer(
            headline: atRisk ? riskHeadline : Self.zoneHeadline(day.recoveryZone),
            sentences: sentences,
            requests: requests
        )
    }

    // MARK: Lines

    private func append(_ blocks: inout [String], _ title: String, _ lines: [String]) {
        if !lines.isEmpty { blocks.append(([title] + lines).joined(separator: "\n")) }
    }

    private func whoopLines(snapshot: DashboardSnapshot, day: DaySummary) -> [String] {
        var lines: [String] = []
        if let recovery = day.recovery?.score {
            lines.append(coreText("- Recovery : \(String(Int(recovery.recoveryScore.rounded())))% (\(day.recoveryZone.label))"))
            if let hrv = recovery.hrvRmssdMilli {
                lines.append(coreText("- VFC (RMSSD) : \(String(format: "%.1f", hrv)) ms"))
            }
            lines.append(coreText("- FC repos : \(String(Int(recovery.restingHeartRate.rounded()))) bpm"))
            if let spo2 = recovery.spo2Percentage {
                let suffix = recovery.spo2IsCandidateEstimate ? " (est. bracelet non validée)" : ""
                lines.append(coreText("- SpO2 : \(String(format: "%.1f", spo2)) %\(suffix)"))
            }
            if let temperature = recovery.skinTempCelsius {
                lines.append(coreText("- Temp. cutanée : \(String(format: "%.2f", temperature)) °C"))
            }
        }
        if let sleep = day.sleep?.score {
            let stages = sleep.stageSummary
            lines.append(coreText("- Sommeil : \(Self.formatHoursMinutes(milli: day.sleepDurationMilli)) dormi sur \(Self.formatHoursMinutes(milli: day.sleepNeededMilli)) requis (performance \(String(Int(sleep.sleepPerformancePercentage.rounded())))%, efficacité \(String(format: "%.1f", sleep.sleepEfficiencyPercentage))%)"))
            lines.append(coreText("- Stades : profond \(String(stages.totalSlowWaveSleepTimeMilli / 60_000)) min, REM \(String(stages.totalRemSleepTimeMilli / 60_000)) min, léger \(String(stages.totalLightSleepTimeMilli / 60_000)) min, éveil \(String(stages.totalAwakeTimeMilli / 60_000)) min"))
            if let rate = sleep.respiratoryRate {
                lines.append(coreText("- Fréquence respiratoire : \(String(format: "%.1f", rate)) par minute"))
            }
        }
        if let strain = day.cycle?.score?.strain {
            lines.append(coreText("- Strain : \(String(format: "%.1f", strain)) / 21"))
        }
        if day.recovery?.score != nil {
            let target = day.strainTarget
            lines.append(coreText("- Cible Strain : \(String(format: "%.1f", target.min))–\(String(format: "%.1f", target.max)) (\(target.label))"))
        }
        if day.caloriesBurned > 0 { lines.append(coreText("- Dépense : \(String(day.caloriesBurned)) kcal")) }
        for workout in day.workouts {
            let meta = WhoopSports.meta(for: workout.sportId, fallbackName: workout.sportName)
            if let score = workout.score {
                let minutes = max(1, score.zoneDurations.totalMilli / 60_000)
                lines.append(coreText("- \(meta.localizedName) (\(String(minutes)) min) : Strain \(String(format: "%.1f", score.strain)), FC moy \(String(score.averageHeartRate)) bpm"))
            } else {
                lines.append(coreText("- \(meta.localizedName) (score en attente)"))
            }
        }
        guard !lines.isEmpty else { return [] }
        let source = snapshot.mode == .bluetooth ? coreText("Bracelet WHOOP 4.0 :") : coreText("Compte WHOOP :")
        return [source] + lines
    }

    private func healthLines(day: DaySummary, phone: CoachPhoneData) -> [String] {
        var lines: [String] = []
        if let health = phone.days[day.date]?.filling(day) {
            if let asleep = health.asleepMinutes {
                lines.append(coreText("- Sommeil : \(Self.formatHoursMinutes(milli: Int(asleep * 60_000))) dormi, sans score"))
            }
            if let deep = health.deepMinutes { lines.append(coreText("- Sommeil profond : \(String(Int(deep.rounded()))) min")) }
            if let rem = health.remMinutes { lines.append(coreText("- Sommeil REM : \(String(Int(rem.rounded()))) min")) }
            if let rate = health.restingHeartRate { lines.append(coreText("- FC repos : \(String(Int(rate.rounded()))) bpm")) }
            if let hrv = health.hrvSdnn { lines.append(coreText("- VFC (SDNN) : \(String(format: "%.1f", hrv)) ms")) }
            if let spo2 = health.spo2 { lines.append(coreText("- SpO2 : \(String(format: "%.1f", spo2)) %")) }
            if let rate = health.respiratoryRate {
                lines.append(coreText("- Fréquence respiratoire : \(String(format: "%.1f", rate)) par minute"))
            }
            if let temperature = health.wristTemperature {
                lines.append(coreText("- Temp. au poignet la nuit : \(String(format: "%.2f", temperature)) °C"))
            }
        }
        let isEn = AppLanguage.current == .english
        if let steps = phone.steps[day.date] {
            if let goal = phone.stepGoal {
                lines.append(isEn
                    ? "- Steps: \(steps) (daily goal: \(goal))"
                    : "- Pas : \(steps) (objectif quotidien : \(goal))")
            } else {
                lines.append(coreText("- Pas : \(String(steps))"))
            }
        } else if let goal = phone.stepGoal {
            lines.append(isEn
                ? "- Daily step goal: \(goal)"
                : "- Objectif quotidien de pas : \(goal)")
        }
        for session in phone.sessions where session.date == day.date {
            let meta = WhoopSports.meta(for: session.sportId)
            lines.append(coreText("- \(meta.localizedName) (\(String(session.minutes)) min)"))
        }
        return lines.isEmpty ? [] : [coreText("iPhone et Apple Santé :")] + lines
    }

    private func telemetryLines(_ telemetry: CoachTelemetryContext) -> [String] {
        func figure(_ value: Double?, _ format: String = "%.2f") -> String? {
            value.map { String(format: format, $0) }
        }
        var values: [(String, String?)] = [
            ("ln(rMSSD)", figure(telemetry.lnRmssdToday)),
            (coreText("HRV z-score"), figure(telemetry.hrvZScore, "%+.2f")),
            (coreText("HRV CV 7j"), figure(telemetry.hrvCV7dPct, "%.1f%%")),
            (coreText("RHR z-score"), figure(telemetry.rhrZScore, "%+.2f")),
            (coreText("Charge aiguë 7j"), figure(telemetry.acuteLoad7d, "%.1f")),
            (coreText("Charge chronique 28j"), figure(telemetry.chronicLoad28d, "%.1f")),
            ("ACWR", figure(telemetry.acwr)),
            (coreText("Monotonie 7j"), figure(telemetry.monotonyIndex7d)),
            (coreText("Dérive circadienne"), figure(telemetry.circadianMidpointDriftMin, "%.0f min")),
        ]
        if let risk = telemetry.illnessRiskLevel {
            values.append((coreText("Risque maladie"), ([risk.label] + telemetry.illnessTriggers).joined(separator: " ; ")))
        }
        return values.compactMap { name, value in value.map { "- \(name) : \($0)" } }
    }

    /// Averages of the last 7 days, from 2 values. WHOOP and Apple Health stay apart.
    private func trendLines(snapshot: DashboardSnapshot, date: String, phone: CoachPhoneData) -> [String] {
        let week = TrendSeries.points(ending: date, count: 7) { _ in nil }.map(\.date)
        let days = snapshot.days.filter { week.contains($0.date) }
        let health = week.compactMap { key in
            phone.days[key]?.filling(snapshot.days.first { $0.date == key })
        }
        func line(_ name: String, _ values: [Double], _ unit: String) -> String? {
            guard values.count >= 2 else { return nil }
            let average = values.reduce(0, +) / Double(values.count)
            return coreText("- \(name) : \(String(format: "%.1f", average)) \(unit) (\(String(values.count)) jours)")
        }
        return [
            line("Recovery (WHOOP)", days.compactMap { $0.recovery?.score?.recoveryScore }, "%"),
            line("Strain (WHOOP)", days.compactMap { $0.cycle?.score?.strain }, "/ 21"),
            line(coreText("VFC RMSSD (WHOOP)"), days.compactMap { $0.recovery?.score?.hrvRmssdMilli }, "ms"),
            line(coreText("FC repos (WHOOP)"), days.compactMap { $0.recovery?.score?.restingHeartRate }, "bpm"),
            line(coreText("Sommeil (Apple Santé)"), health.compactMap { $0.asleepMinutes.map { $0 / 60 } }, "h"),
            line(coreText("FC repos (Apple Santé)"), health.compactMap(\.restingHeartRate), "bpm"),
            line(coreText("VFC SDNN (Apple Santé)"), health.compactMap(\.hrvSdnn), "ms"),
        ].compactMap { $0 }
    }
}
