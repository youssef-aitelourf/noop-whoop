// Names shown on screen or given to the coach, in the app's language. The `labelFr` values stay as they
// are: some are stored or compared, so they must not change with the language.

extension DataMode {
    public var label: String {
        switch self {
        case .bluetooth: labelFr
        case .phone: coreText("Mes données")
        case .synthetic: coreText("Synthétique")
        case .live: coreText("API Cloud")
        }
    }
}

extension SyntheticScenario {
    public var title: String {
        switch self {
        case .balanced: coreText("Équilibré")
        case .peakTraining: coreText("Pic d'entraînement")
        case .overreaching: coreText("Surentraînement")
        case .recoveryWeek: coreText("Récupération")
        }
    }

    public var subtitle: String {
        switch self {
        case .balanced: coreText("Routine sportive régulière, majorité verte et jaune")
        case .peakTraining: coreText("Bloc intensif, strain 15–19 et VFC solide")
        case .overreaching: coreText("VFC en baisse, FC repos élevée, dette de sommeil")
        case .recoveryWeek: coreText("Deload, sommeil réparateur, récupérations 75–95%")
        }
    }
}

extension RecoveryZone {
    public var label: String {
        switch self {
        case .green: coreText("Zone Verte")
        case .yellow: coreText("Zone Jaune")
        case .red: coreText("Zone Rouge")
        }
    }
}

extension HealthMetricStatus {
    public var label: String {
        switch self {
        case .optimal: coreText("Dans la norme")
        case .warning: coreText("À surveiller")
        case .alert: coreText("Hors norme")
        }
    }
}

extension HealthMonitorMetric {
    public var label: String {
        switch kind {
        case .rhr: coreText("Fréquence cardiaque au repos")
        case .hrv: coreText("Variabilité FC (RMSSD)")
        case .respiratoryRate: coreText("Fréquence respiratoire")
        case .spo2: coreText("Oxygène sanguin (SpO2)")
        case .skinTemp: coreText("Température cutanée")
        }
    }

    public var shortName: String {
        switch kind {
        case .rhr: coreText("FC Repos")
        case .hrv: coreText("VFC")
        case .respiratoryRate, .spo2, .skinTemp: shortLabel
        }
    }
}

extension StrainTarget {
    public var label: String {
        switch labelFr {
        case "All Out / Pic": coreText("All Out / Pic")
        case "Optimal élevé": coreText("Optimal élevé")
        case "Maintien actif": coreText("Maintien actif")
        case "Modéré": coreText("Modéré")
        case "Récupération active": coreText("Récupération active")
        default: labelFr
        }
    }
}

extension AiProvider {
    public var displayName: String {
        switch self {
        case .auto: coreText("Auto-détection")
        case .gemini: "Google Gemini"
        case .openrouter: "OpenRouter"
        case .anthropic: "Anthropic (Claude)"
        case .openai: "OpenAI (GPT)"
        }
    }
}

extension StrapConnectionState {
    public var label: String {
        switch self {
        case .bluetoothUnavailable: coreText("Bluetooth indisponible")
        case .disconnected: coreText("Déconnecté")
        case .scanning: coreText("Recherche WHOOP 4.0…")
        case .connecting: coreText("Connexion…")
        case .handshaking: coreText("Initialisation…")
        case .connected: coreText("Connecté")
        case .syncingHistory: coreText("Synchro mémoire…")
        }
    }
}

extension CoachMemoryCategory {
    public var label: String {
        switch self {
        case .goal: coreText("Objectif")
        case .injury: coreText("Blessure / Douleur")
        case .preference: coreText("Préférence")
        case .physiology: coreText("Physiologie")
        case .note: coreText("Note")
        }
    }
}

extension IllnessRiskLevel {
    public var label: String {
        switch self {
        case .low: coreText("Faible")
        case .moderate: coreText("Vigilance")
        case .elevated: coreText("Élevé")
        }
    }
}

extension HabitKey {
    public var label: String {
        switch self {
        case .hydration: coreText("Hydratation 2.5L+")
        case .magnesium: coreText("Magnésium le soir")
        case .sauna: coreText("Sauna / Récupération")
        case .meditation: coreText("Respiration / Calme")
        case .lateCaffeine: coreText("Caféine après 15h")
        case .alcohol: coreText("Alcool")
        case .lateMeal: coreText("Repas tardif (< 2h)")
        case .lateScreens: coreText("Écrans tardifs")
        case .highStress: coreText("Stress élevé")
        }
    }

    public var detail: String {
        switch self {
        case .hydration: coreText("Bonne hydratation tout au long de la journée")
        case .magnesium: coreText("Magnésium bisglycinate avant le coucher")
        case .sauna: coreText("Séance de sauna, mobilité ou bain froid")
        case .meditation: coreText("Cohérence cardiaque ou méditation 10+ min")
        case .lateCaffeine: coreText("Café, thé fort ou pré-workout tardif")
        case .alcohol: coreText("Consommation d'alcool en soirée")
        case .lateMeal: coreText("Dîner lourd moins de 2h avant le coucher")
        case .lateScreens: coreText("Écrans dans la dernière heure avant de dormir")
        case .highStress: coreText("Journée mentalement intense ou charge forte")
        }
    }
}

extension HabitDefinition {
    public var label: String { key.label }
    public var detail: String { key.detail }
}

extension HabitImpact {
    public var label: String { key.label }
}

extension SportMeta {
    public var localizedName: String { AppLanguage.current == .english ? name : nameFr }
}
