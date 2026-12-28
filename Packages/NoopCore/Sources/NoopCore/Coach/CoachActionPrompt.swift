import Foundation

/// Tells the coach what it can change and gives each item a reference. Never cut: every list is bounded.
enum CoachActionPrompt {
    static func block(_ context: CoachActionContext) -> String {
        var blocks = [rules(context), now(context)]
        blocks.append(contentsOf: [foods(context), sessions(context), weights(context), memory(context), alarms(context), decisions(context)].compactMap { $0 })
        blocks.append(actions(context))
        return blocks.joined(separator: "\n\n")
    }

    private static func rules(_ context: CoachActionContext) -> String {
        var rules = coreText("""
        === PROPOSITIONS ===
        Tu PEUX faire tous les changements de la liste « Actions » : propose-les, l'athlète les valide avec un bouton. Ne dis jamais que tu ne peux pas changer ce qu'elle couvre, ne l'envoie pas le faire à la main, n'écris jamais « noté », « corrigé », « supprimé » ni « enregistré » : rien ne change avant son accord. Écris plutôt « Voici ta séance, à valider. »
        - Propose s'il le demande, ou s'il dit ce qu'il a mangé, fait ou pesé.
        - Avec des propositions : une seule phrase courte, puis les balises à la fin, une par ligne, 6 au plus. N'en parle pas.
        - Utilise seulement les références des listes ci-dessous (F, S, W, M).
        - Une séance déjà faite va dans une action « session », jamais dans un visuel « plan ».
        - N'invente ni charge, ni répétitions, ni valeur nutritionnelle (l'app cherche les aliments dans sa base). Un champ qu'il n'a pas dit s'omet : heure, durée, repas. Séance « ce matin » sans heure : moment (morning, midday, afternoon, evening), pas time.
        - Dates AAAA-MM-JJ, heures HH:MM, jamais dans le futur.
        """)
        if context.hasAccount, !context.foods.isEmpty {
            rules += "\n" + coreText("- L'heure des repas n'est pas suivie, seulement le jour et le repas : ne la demande pas et n'en parle pas. Des aliments de repas différents : un « edit_food » par repas, avec tous ses aliments dans « items ». « Le reste » = les aliments de ce jour que l'athlète n'a pas nommés.")
        }
        if !context.alarms.isEmpty {
            let isEn = AppLanguage.current == .english
            rules += "\n" + (isEn
                ? "- For WHOOP alarms, use references A1… from the alarms list below."
                : "- Pour les alarmes WHOOP, utilise les références A1… de la liste ci-dessous.")
        }
        return rules
    }

    private static func now(_ context: CoachActionContext) -> String {
        coreText("Maintenant : \(day(context.now, context)) \(context.today), \(context.time(of: context.now)). Hier : \(LocalDay.key(for: context.day(-1), timeZone: context.timeZone)).")
    }

    private static func day(_ date: Date, _ context: CoachActionContext) -> String {
        var style = Date.FormatStyle(locale: AppLanguage.current.locale, timeZone: context.timeZone).weekday(.wide)
        style.calendar = context.calendar
        return date.formatted(style)
    }

    // MARK: Lists

    private static func list(_ title: String, _ lines: [String]) -> String? {
        lines.isEmpty ? nil : ([title] + lines).joined(separator: "\n")
    }

    private static func short(_ text: String, _ length: Int) -> String {
        String(text.replacing("\n", with: " ").unicodeScalars.prefix(length))
    }

    private static func foods(_ context: CoachActionContext) -> String? {
        guard context.hasAccount else { return nil }
        var lines: [String] = []
        var date = ""
        for (index, entry) in context.listedFoods.enumerated() {
            if entry.date != date {
                date = entry.date
                let name = context.instant(date: date, time: "12:00").map { day($0, context) + " " } ?? ""
                lines.append("\(name)\(date) :")
            }
            let brand = entry.brand.map { " (\(short($0, 30)))" } ?? ""
            lines.append("F\(index + 1) \(entry.meal.promptName) : \(short(entry.foodName, 60))\(brand), \(Int(entry.grams.rounded())) g")
        }
        return list(coreText("Aliments notés (référence, repas) :"), lines)
    }

    private static func sessions(_ context: CoachActionContext) -> String? {
        let lines = context.listedSessions.enumerated().map { index, session in
            let sport = WhoopSports.meta(for: session.sportId).localizedName
            var line = "S\(index + 1) \(session.date) \(context.time(of: session.start)), \(session.minutes) min, \(sport)"
            // The exercises of older sessions are not repeated.
            if index < 8, let exercises = session.exercises, !exercises.isEmpty {
                line += " : " + short(exercises.map(exercise).joined(separator: " ; "), 500)
            }
            if let note = session.note { line += " (\(short(note, 80)))" }
            return line
        }
        return list(coreText("Séances :"), lines)
    }

    private static func exercise(_ exercise: SessionExercise) -> String {
        var parts = [exercise.name]
        if let sets = exercise.sets { parts.append(exercise.reps.map { "\(sets)x\($0)" } ?? "\(sets)x") }
        else if let reps = exercise.reps { parts.append(reps) }
        if let kilograms = exercise.kilograms { parts.append("\(NutritionFigure.text(kilograms, grouping: false)) kg") }
        if let note = exercise.note { parts.append("(\(note))") }
        return parts.joined(separator: " ")
    }

    private static func weights(_ context: CoachActionContext) -> String? {
        let lines = context.listedWeights.enumerated().map { index, entry in
            "W\(index + 1) \(entry.date) \(NutritionFigure.text(entry.kilograms, grouping: false)) kg"
        }
        return list(coreText("Pesées :"), lines)
    }

    private static func memory(_ context: CoachActionContext) -> String? {
        let lines = context.listedMemory.enumerated().map { index, item in
            "M\(index + 1) [\(item.category.label)] \(short(item.content, 150))"
        }
        return list(coreText("Mémoire :"), lines)
    }

    private static func alarms(_ context: CoachActionContext) -> String? {
        let isEn = AppLanguage.current == .english
        let lines = context.listedAlarms.enumerated().map { index, alarm in
            let state = alarm.isEnabled ? (isEn ? "enabled" : "active") : (isEn ? "disabled" : "désactivée")
            let repeatText = isEn ? alarm.repeatSummaryEN : alarm.repeatSummaryFR
            let label = alarm.label.isEmpty ? "" : " « \(short(alarm.label, 40)) »"
            return "A\(index + 1) \(alarm.formattedTime)\(label) (\(repeatText), \(state))"
        }
        return list(isEn ? "WHOOP alarms:" : "Alarmes WHOOP :", lines)
    }

    private static func decisions(_ context: CoachActionContext) -> String? {
        let lines = context.recentDecisions.compactMap { event -> String? in
            guard let action = event.action, let outcome = event.outcome else { return nil }
            let word = switch outcome {
            case .accepted: coreText("acceptée")
            case .refused: coreText("refusée")
            case .failed: coreText("échec, rien d'enregistré")
            }
            return "- \(word) : \(short(action.summary, 160))"
        }
        return list(coreText("Dernières décisions :"), Array(lines.prefix(10)))
    }

    // MARK: Actions

    /// Only what can be done now.
    private static func actions(_ context: CoachActionContext) -> String {
        var lines = [coreText("Actions (le « ? » marque un champ facultatif, à omettre) :")]
        if context.hasAccount {
            lines.append(coreText("<action>{\"type\":\"food\",\"foods\":\"2 œufs et une tranche de pain\",\"date\":\"?\",\"meal\":\"?\"}</action> noter des aliments mangés, avec ses mots ;"))
            if !context.foods.isEmpty {
                lines.append(coreText("<action>{\"type\":\"edit_food\",\"items\":[\"F1\",\"F3\"],\"meal\":\"breakfast\"}</action> changer date, meal (breakfast, lunch, dinner, snack) ou grams (un seul aliment) ;"))
                lines.append(coreText("<action>{\"type\":\"delete_food\",\"items\":[\"F2\"]}</action> supprimer des aliments ;"))
            }
            lines.append(coreText("<action>{\"type\":\"goals\",\"protein\":160,\"net_carbs\":200,\"fat\":70}</action> nouvel objectif, les trois macros en grammes (kcal = 4 x protéines + 4 x glucides nets + 9 x lipides) ;"))
        }
        lines.append(coreText("<action>{\"type\":\"weight\",\"kilograms\":74.8,\"date\":\"?\"}</action> noter son poids ;"))
        if !context.weights.isEmpty {
            lines.append(coreText("<action>{\"type\":\"delete_weight\",\"item\":\"W1\"}</action> supprimer une pesée ;"))
        }
        lines.append(coreText("<action>{\"type\":\"session\",\"sport\":45,\"date\":\"?\",\"time\":\"?\",\"moment\":\"?\",\"minutes\":\"?\",\"exercises\":[{\"name\":\"Développé couché\",\"sets\":4,\"reps\":\"8\",\"kilograms\":\"?\",\"note\":\"lourd\"}],\"note\":\"?\"}</action> noter une séance faite, avec tous ses exercices (un superset se dit dans note) ;"))
        if !context.sessions.isEmpty {
            lines.append(coreText("<action>{\"type\":\"edit_session\",\"item\":\"S1\",\"minutes\":75}</action> changer une séance, avec les champs de session qui changent (exercises remplace toute la liste) ;"))
            lines.append(coreText("<action>{\"type\":\"delete_session\",\"item\":\"S1\"}</action> supprimer une séance ;"))
        }
        if context.isJournalEnabled {
            let habits = HabitKey.allCases.map { "\($0.rawValue) (\($0.label))" }.joined(separator: ", ")
            lines.append(coreText("<action>{\"type\":\"journal\",\"date\":\"?\",\"habits\":{\"alcohol\":true},\"notes\":\"?\"}</action> remplir le journal ; habitudes : \(habits) ;"))
        }
        lines.append(coreText("<action>{\"type\":\"remember\",\"category\":\"goal\",\"content\":\"...\"}</action> retenir une chose durable (goal, injury, preference, physiology, note) ;"))
        if !context.memory.isEmpty {
            lines.append(coreText("<action>{\"type\":\"forget\",\"item\":\"M1\"}</action> oublier une note."))
        }
        let isEn = AppLanguage.current == .english
        lines.append(isEn
            ? "<action>{\"type\":\"step_goal\",\"steps\":10000}</action> change the daily step goal (1000-50000, or null to reset to usual steps);"
            : "<action>{\"type\":\"step_goal\",\"steps\":10000}</action> changer l'objectif quotidien de pas (1000 à 50000, ou null pour revenir aux pas habituels) ;")
        lines.append(isEn
            ? "<action>{\"type\":\"alarm\",\"time\":\"07:00\",\"label\":\"?\",\"weekdays\":[\"mon\",\"tue\",\"wed\",\"thu\",\"fri\"]}</action> add and arm a WHOOP alarm (24h HH:MM; omit weekdays for one-shot; days: mon, tue, wed, thu, fri, sat, sun);"
            : "<action>{\"type\":\"alarm\",\"time\":\"07:00\",\"label\":\"?\",\"weekdays\":[\"mon\",\"tue\",\"wed\",\"thu\",\"fri\"]}</action> ajouter et armer une alarme WHOOP (heure 24h HH:MM ; omettre weekdays pour une seule fois ; jours : mon, tue, wed, thu, fri, sat, sun) ;")
        if !context.alarms.isEmpty {
            lines.append(isEn
                ? "<action>{\"type\":\"toggle_alarm\",\"item\":\"A1\",\"enabled\":true}</action> enable or disable a WHOOP alarm (A1...);"
                : "<action>{\"type\":\"toggle_alarm\",\"item\":\"A1\",\"enabled\":true}</action> activer ou désactiver une alarme WHOOP (A1...) ;")
            lines.append(isEn
                ? "<action>{\"type\":\"delete_alarm\",\"item\":\"A1\"}</action> delete a WHOOP alarm (A1...)."
                : "<action>{\"type\":\"delete_alarm\",\"item\":\"A1\"}</action> supprimer une alarme WHOOP (A1...).")
        }
        let sports = EnergyExpenditure.sports.map { "\($0.id) \($0.localizedName)" }.joined(separator: ", ")
        lines.append(coreText("Sports (id) : \(sports)."))
        return lines.joined(separator: "\n")
    }
}
