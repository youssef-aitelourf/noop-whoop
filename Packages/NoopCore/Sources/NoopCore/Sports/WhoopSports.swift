import Foundation

public enum SportCategory: String, Sendable, Equatable {
    case cardio
    case strength
    case combat
    case mind
    case sport
}

public struct SportMeta: Sendable, Equatable {
    public let id: Int
    public let name: String
    public let nameFr: String
    public let sfSymbol: String
    public let category: SportCategory

    public init(id: Int, name: String, nameFr: String, sfSymbol: String, category: SportCategory) {
        self.id = id
        self.name = name
        self.nameFr = nameFr
        self.sfSymbol = sfSymbol
        self.category = category
    }
}

public enum WhoopSports {
    public static let catalog: [Int: SportMeta] = [
        -1: SportMeta(id: -1, name: "Activity", nameFr: "Activité", sfSymbol: "figure.mixed.cardio", category: .cardio),
        0: SportMeta(id: 0, name: "Running", nameFr: "Course à pied", sfSymbol: "figure.run", category: .cardio),
        1: SportMeta(id: 1, name: "Cycling", nameFr: "Cyclisme", sfSymbol: "figure.outdoor.cycle", category: .cardio),
        16: SportMeta(id: 16, name: "Basketball", nameFr: "Basketball", sfSymbol: "figure.basketball", category: .sport),
        17: SportMeta(id: 17, name: "Rowing", nameFr: "Aviron", sfSymbol: "figure.rower", category: .cardio),
        33: SportMeta(id: 33, name: "Swimming", nameFr: "Natation", sfSymbol: "figure.pool.swim", category: .cardio),
        34: SportMeta(id: 34, name: "Tennis", nameFr: "Tennis", sfSymbol: "figure.tennis", category: .sport),
        39: SportMeta(id: 39, name: "Boxing", nameFr: "Boxe", sfSymbol: "figure.boxing", category: .combat),
        43: SportMeta(id: 43, name: "Functional Fitness", nameFr: "Fitness Fonctionnel", sfSymbol: "figure.highintensity.intervaltraining", category: .strength),
        44: SportMeta(id: 44, name: "Yoga", nameFr: "Yoga", sfSymbol: "figure.yoga", category: .mind),
        45: SportMeta(id: 45, name: "Weightlifting", nameFr: "Musculation", sfSymbol: "dumbbell.fill", category: .strength),
        48: SportMeta(id: 48, name: "Cross-Training", nameFr: "HIIT / Cross-Training", sfSymbol: "flame.fill", category: .strength),
        52: SportMeta(id: 52, name: "Hiking", nameFr: "Randonnée", sfSymbol: "figure.hiking", category: .cardio),
        63: SportMeta(id: 63, name: "Walking", nameFr: "Marche active", sfSymbol: "figure.walk", category: .cardio),
        70: SportMeta(id: 70, name: "Meditation", nameFr: "Méditation", sfSymbol: "brain.head.profile", category: .mind),
        71: SportMeta(id: 71, name: "Other", nameFr: "Autre entraînement", sfSymbol: "bolt.heart.fill", category: .sport),
        84: SportMeta(id: 84, name: "Padel", nameFr: "Padel", sfSymbol: "figure.racquetball", category: .sport),
        88: SportMeta(id: 88, name: "Ice Bath", nameFr: "Bain froid", sfSymbol: "snowflake", category: .mind),
        96: SportMeta(id: 96, name: "HIIT", nameFr: "HIIT", sfSymbol: "heart.circle.fill", category: .cardio),
        233: SportMeta(id: 233, name: "Sauna", nameFr: "Sauna", sfSymbol: "thermometer.sun.fill", category: .mind),
    ]

    public static func meta(for sportId: Int, fallbackName: String? = nil) -> SportMeta {
        if let found = catalog[sportId] {
            return found
        }
        return SportMeta(
            id: sportId,
            name: fallbackName ?? "Activity",
            nameFr: fallbackName ?? "Sport #\(sportId)",
            sfSymbol: "figure.mixed.cardio",
            category: .sport
        )
    }
}

public enum NoopHabits {
    public static let definitions: [HabitDefinition] = [
        HabitDefinition(
            key: .hydration,
            labelFr: "Hydratation 2.5L+",
            descriptionFr: "Bonne hydratation tout au long de la journée",
            sfSymbol: "drop.fill",
            category: .positive
        ),
        HabitDefinition(
            key: .magnesium,
            labelFr: "Magnésium le soir",
            descriptionFr: "Magnésium bisglycinate avant le coucher",
            sfSymbol: "pills.fill",
            category: .positive
        ),
        HabitDefinition(
            key: .sauna,
            labelFr: "Sauna / Récupération",
            descriptionFr: "Séance de sauna, mobilité ou bain froid",
            sfSymbol: "flame.fill",
            category: .positive
        ),
        HabitDefinition(
            key: .meditation,
            labelFr: "Respiration / Calme",
            descriptionFr: "Cohérence cardiaque ou méditation 10+ min",
            sfSymbol: "wind",
            category: .positive
        ),
        HabitDefinition(
            key: .lateCaffeine,
            labelFr: "Caféine après 15h",
            descriptionFr: "Café, thé fort ou pré-workout tardif",
            sfSymbol: "cup.and.saucer.fill",
            category: .negative
        ),
        HabitDefinition(
            key: .alcohol,
            labelFr: "Alcool",
            descriptionFr: "Consommation d'alcool en soirée",
            sfSymbol: "wineglass.fill",
            category: .negative
        ),
        HabitDefinition(
            key: .lateMeal,
            labelFr: "Repas tardif (< 2h)",
            descriptionFr: "Dîner lourd moins de 2h avant le coucher",
            sfSymbol: "fork.knife",
            category: .negative
        ),
        HabitDefinition(
            key: .lateScreens,
            labelFr: "Écrans tardifs",
            descriptionFr: "Écrans dans la dernière heure avant de dormir",
            sfSymbol: "iphone",
            category: .negative
        ),
        HabitDefinition(
            key: .highStress,
            labelFr: "Stress élevé",
            descriptionFr: "Journée mentalement intense ou charge forte",
            sfSymbol: "bolt.fill",
            category: .negative
        ),
    ]
}
