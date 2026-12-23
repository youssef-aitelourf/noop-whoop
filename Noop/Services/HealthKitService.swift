import Foundation
import HealthKit
import NoopCore

struct HealthKitSnapshot: Sendable {
    var steps: [String: Int] = [:]
    var meters: [String: Double] = [:]
    var weights: [WeightEntry] = []
    var workouts: [ManualSession] = []
    var vitals: [String: PhoneHealthDay] = [:]
}

enum HealthKitError: LocalizedError, Sendable {
    case unavailable
    case missingEntitlement
    case authorizationDenied
    case failed(String)

    var errorDescription: String? {
        switch self {
        case .unavailable:
            String(localized: "Apple Santé n'est pas disponible sur cet appareil.")
        case .missingEntitlement:
            String(localized: "L'autorisation Apple Santé a été retirée à l'installation de Noop. Active HealthKit pour Noop depuis ton Mac (scripts/enable-healthkit.sh), puis mets l'app à jour dans SideStore.")
        case .authorizationDenied:
            String(localized: "Accès à Apple Santé refusé. Vérifie les autorisations dans Réglages iOS → Santé → Accès aux données et appareils → Noop.")
        case .failed(let message):
            String(localized: "Erreur Apple Santé : \(message)")
        }
    }
}

/// Native Apple Health (HealthKit) bridge. Isolated in an actor so `HKHealthStore` stays thread-safe
/// under Swift 6 strict concurrency and is never instantiated until the user enables Apple Health.
actor HealthKitService {
    private static let entryIdMetadataKey = "NoopEntryID"

    private var store: HKHealthStore?

    nonisolated static var isAvailable: Bool {
        HKHealthStore.isHealthDataAvailable()
    }

    private func healthStore() throws -> HKHealthStore {
        guard HKHealthStore.isHealthDataAvailable() else {
            throw HealthKitError.unavailable
        }
        if let store { return store }
        let created = HKHealthStore()
        self.store = created
        return created
    }

    // MARK: Authorization

    func requestAuthorization(preferences: HealthKitSyncPreferences) async throws {
        let store = try healthStore()
        let readTypes = Self.readTypes(for: preferences)
        let shareTypes = Self.shareTypes(for: preferences)
        guard !readTypes.isEmpty || !shareTypes.isEmpty else { return }

        do {
            try await store.requestAuthorization(toShare: shareTypes, read: readTypes)
        } catch {
            throw Self.mapError(error)
        }
    }

    /// Asks only when a type was never asked for, so that a sync does not bring the sheet back.
    func requestNewAuthorization(preferences: HealthKitSyncPreferences) async throws {
        let store = try healthStore()
        let readTypes = Self.readTypes(for: preferences)
        let shareTypes = Self.shareTypes(for: preferences)
        guard !readTypes.isEmpty || !shareTypes.isEmpty else { return }
        do {
            let status = try await store.statusForAuthorizationRequest(toShare: shareTypes, read: readTypes)
            if status == .shouldRequest {
                try await requestAuthorization(preferences: preferences)
            }
        } catch {
            throw Self.mapError(error)
        }
    }

    // MARK: Read

    func fetchRecentData(days: Int = 30, preferences: HealthKitSyncPreferences) async throws -> HealthKitSnapshot {
        let store = try healthStore()
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let now = Date()
        let todayStart = calendar.startOfDay(for: now)
        let start = calendar.date(byAdding: .day, value: -(max(1, days) - 1), to: todayStart) ?? todayStart

        var snapshot = HealthKitSnapshot()

        do {
            if preferences.syncSteps {
                snapshot.steps = try await fetchDailyCumulativeInts(
                    store: store,
                    identifier: .stepCount,
                    unit: .count(),
                    start: start,
                    end: now,
                    calendar: calendar
                )
                snapshot.meters = try await fetchDailyStatistics(
                    store: store,
                    identifier: .distanceWalkingRunning,
                    unit: .meter(),
                    start: start,
                    end: now,
                    calendar: calendar
                )
            }

            if preferences.syncWeight {
                snapshot.weights = try await fetchDailyWeights(
                    store: store,
                    start: start,
                    end: now
                )
            }

            if preferences.readsVitals {
                snapshot.vitals = try await fetchVitals(store: store, start: start, end: now, calendar: calendar)
            }

            if preferences.syncWorkouts {
                snapshot.workouts = try await fetchWorkouts(
                    store: store,
                    start: start,
                    end: now
                )
            }
        } catch {
            throw Self.mapError(error)
        }

        return snapshot
    }

    // MARK: Write

    func saveWeight(_ kilograms: Double, on date: String) async throws {
        guard WeightLog.validRange.contains(kilograms) else { return }
        let store = try healthStore()
        guard let type = HKQuantityType.quantityType(forIdentifier: .bodyMass) else { return }

        let sampleDate = HealthKitSyncLogic.weightSampleDate(for: date)
        let quantity = HKQuantity(unit: .gramUnit(with: .kilo), doubleValue: kilograms)
        let metadata: [String: Any] = [
            HKMetadataKeySyncIdentifier: HealthKitSyncLogic.weightSyncIdentifier(for: date),
            HKMetadataKeySyncVersion: Self.syncVersion(),
        ]
        let sample = HKQuantitySample(type: type, quantity: quantity, start: sampleDate, end: sampleDate, metadata: metadata)
        do {
            try await store.save(sample)
        } catch {
            throw Self.mapError(error)
        }
    }

    /// Only what Noop wrote itself: a scale's own measurements stay in Apple Health.
    func deleteWeight(on date: String) async throws {
        let store = try healthStore()
        guard let type = HKQuantityType.quantityType(forIdentifier: .bodyMass) else { return }
        let predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [
            HKQuery.predicateForObjects(
                withMetadataKey: HKMetadataKeySyncIdentifier,
                allowedValues: [HealthKitSyncLogic.weightSyncIdentifier(for: date)]
            ),
            HKQuery.predicateForObjects(from: HKSource.default()),
        ])
        do {
            _ = try await store.deleteObjects(of: type, predicate: predicate)
        } catch {
            throw Self.mapError(error)
        }
    }

    func saveNutritionEntry(_ entry: NutritionEntry) async throws {
        let store = try healthStore()
        // A nutrient that an edit brought to zero is not written again: its old value must go.
        try await deleteNutritionEntry(id: entry.id)
        let payload = HealthKitSyncLogic.nutritionPayload(for: entry)
        let version = Self.syncVersion()

        let specs: [(HKQuantityTypeIdentifier, HKUnit, Double, String)] = [
            (.dietaryEnergyConsumed, .kilocalorie(), payload.kcal, "kcal"),
            (.dietaryProtein, .gram(), payload.proteinGrams, "protein"),
            (.dietaryCarbohydrates, .gram(), payload.carbsGrams, "carbs"),
            (.dietaryFatTotal, .gram(), payload.fatGrams, "fat"),
        ]

        var samples: [HKQuantitySample] = []
        for (identifier, unit, value, key) in specs where value > 0 {
            guard let type = HKQuantityType.quantityType(forIdentifier: identifier) else { continue }
            let metadata: [String: Any] = [
                HKMetadataKeySyncIdentifier: payload.syncIdentifier(nutrient: key),
                HKMetadataKeySyncVersion: version,
                HKMetadataKeyFoodType: payload.foodName,
                Self.entryIdMetadataKey: payload.entryId,
            ]
            let sample = HKQuantitySample(
                type: type,
                quantity: HKQuantity(unit: unit, doubleValue: value),
                start: payload.date,
                end: payload.date,
                metadata: metadata
            )
            samples.append(sample)
        }
        guard !samples.isEmpty else { return }

        do {
            try await store.save(samples)
        } catch {
            throw Self.mapError(error)
        }
    }

    func deleteNutritionEntry(id: UUID) async throws {
        let store = try healthStore()
        let entryId = id.uuidString.lowercased()
        let identifiers: [HKQuantityTypeIdentifier] = [
            .dietaryEnergyConsumed,
            .dietaryProtein,
            .dietaryCarbohydrates,
            .dietaryFatTotal,
        ]
        let byEntry = HKQuery.predicateForObjects(withMetadataKey: Self.entryIdMetadataKey, allowedValues: [entryId])
        let byApp = HKQuery.predicateForObjects(from: HKSource.default())
        let predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [byEntry, byApp])

        for identifier in identifiers {
            guard let type = HKQuantityType.quantityType(forIdentifier: identifier) else { continue }
            do {
                _ = try await store.deleteObjects(of: type, predicate: predicate)
            } catch {
                // Deleting an entry that was never synced to HealthKit is not a user-facing error.
                continue
            }
        }
    }

    // MARK: Private queries

    private func fetchDailyCumulativeInts(
        store: HKHealthStore,
        identifier: HKQuantityTypeIdentifier,
        unit: HKUnit,
        start: Date,
        end: Date,
        calendar: Calendar
    ) async throws -> [String: Int] {
        guard let type = HKQuantityType.quantityType(forIdentifier: identifier) else { return [:] }
        let predicate = HKQuery.predicateForSamples(withStart: start, end: end, options: .strictStartDate)
        let descriptor = HKStatisticsCollectionQueryDescriptor(
            predicate: .quantitySample(type: type, predicate: predicate),
            options: .cumulativeSum,
            anchorDate: start,
            intervalComponents: DateComponents(day: 1)
        )
        let collection = try await descriptor.result(for: store)
        var totals: [String: Int] = [:]
        collection.enumerateStatistics(from: start, to: end) { statistics, _ in
            guard let sum = statistics.sumQuantity() else { return }
            let value = Int(sum.doubleValue(for: unit).rounded())
            if value > 0 {
                totals[LocalDay.key(for: statistics.startDate, timeZone: calendar.timeZone)] = value
            }
        }
        return totals
    }

    /// One sum or one average per day.
    private func fetchDailyStatistics(
        store: HKHealthStore,
        identifier: HKQuantityTypeIdentifier,
        unit: HKUnit,
        options: HKStatisticsOptions = .cumulativeSum,
        start: Date,
        end: Date,
        calendar: Calendar
    ) async throws -> [String: Double] {
        guard let type = HKQuantityType.quantityType(forIdentifier: identifier) else { return [:] }
        let predicate = HKQuery.predicateForSamples(withStart: start, end: end, options: .strictStartDate)
        let descriptor = HKStatisticsCollectionQueryDescriptor(
            predicate: .quantitySample(type: type, predicate: predicate),
            options: options,
            anchorDate: start,
            intervalComponents: DateComponents(day: 1)
        )
        let collection = try await descriptor.result(for: store)
        var totals: [String: Double] = [:]
        collection.enumerateStatistics(from: start, to: end) { statistics, _ in
            let quantity = options == .cumulativeSum ? statistics.sumQuantity() : statistics.averageQuantity()
            guard let quantity else { return }
            let value = quantity.doubleValue(for: unit)
            if value > 0 {
                totals[LocalDay.key(for: statistics.startDate, timeZone: calendar.timeZone)] = value
            }
        }
        return totals
    }

    private func fetchDailyWeights(
        store: HKHealthStore,
        start: Date,
        end: Date
    ) async throws -> [WeightEntry] {
        guard let type = HKQuantityType.quantityType(forIdentifier: .bodyMass) else { return [] }
        let predicate = HKQuery.predicateForSamples(withStart: start, end: end, options: .strictStartDate)
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.quantitySample(type: type, predicate: predicate)],
            sortDescriptors: [SortDescriptor(\.endDate, order: .forward)]
        )
        let samples = try await descriptor.result(for: store)
        var byDay: [String: WeightEntry] = [:]
        for sample in samples {
            let kg = sample.quantity.doubleValue(for: .gramUnit(with: .kilo))
            guard WeightLog.validRange.contains(kg) else { continue }
            let day = LocalDay.key(for: sample.endDate)
            byDay[day] = WeightEntry(date: day, kilograms: (kg * 10).rounded() / 10)
        }
        return byDay.values.sorted { $0.date < $1.date }
    }

    private func fetchWorkouts(
        store: HKHealthStore,
        start: Date,
        end: Date
    ) async throws -> [ManualSession] {
        let predicate = HKQuery.predicateForSamples(withStart: start, end: end, options: .strictStartDate)
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.workout(predicate)],
            sortDescriptors: [SortDescriptor(\.startDate, order: .forward)]
        )
        let workouts = try await descriptor.result(for: store)
        var sessions: [ManualSession] = []
        for workout in workouts {
            let minutes = Int((workout.duration / 60).rounded())
            guard minutes > 0 else { continue }
            sessions.append(ManualSession(
                id: workout.uuid,
                date: LocalDay.key(for: workout.startDate),
                sportId: Self.whoopSportId(for: workout.workoutActivityType),
                start: workout.startDate,
                minutes: minutes,
                steps: await steps(during: workout, store: store),
                fromAppleHealth: true
            ))
        }
        return sessions
    }

    /// The steps of a run are in the day's steps too: without them, the run would count twice.
    private func steps(during workout: HKWorkout, store: HKHealthStore) async -> Int {
        guard let type = HKQuantityType.quantityType(forIdentifier: .stepCount) else { return 0 }
        let period = HKQuery.predicateForSamples(withStart: workout.startDate, end: workout.endDate)
        let descriptor = HKStatisticsQueryDescriptor(
            predicate: .quantitySample(type: type, predicate: period), options: .cumulativeSum
        )
        // No steps recorded is an error for HealthKit, and simply zero here.
        let sum = try? await descriptor.result(for: store)?.sumQuantity()
        return Int((sum?.doubleValue(for: .count()) ?? 0).rounded())
    }

    // MARK: Vitals

    /// A type that cannot be read is left empty: it must not lose the others.
    private func fetchVitals(
        store: HKHealthStore, start: Date, end: Date, calendar: Calendar
    ) async throws -> [String: PhoneHealthDay] {
        var days: [String: PhoneHealthDay] = [:]
        func set(_ values: [String: Double], _ keyPath: WritableKeyPath<PhoneHealthDay, Double?>) {
            for (day, value) in values {
                days[day, default: PhoneHealthDay(date: day)][keyPath: keyPath] = value
            }
        }

        let perMinute = HKUnit.count().unitDivided(by: .minute())
        let measures: [(HKQuantityTypeIdentifier, HKUnit, HKStatisticsOptions, WritableKeyPath<PhoneHealthDay, Double?>)] = [
            (.restingHeartRate, perMinute, .discreteAverage, \.restingHeartRate),
            (.heartRateVariabilitySDNN, .secondUnit(with: .milli), .discreteAverage, \.hrvSdnn),
            (.oxygenSaturation, .percent(), .discreteAverage, \.spo2),
            (.respiratoryRate, perMinute, .discreteAverage, \.respiratoryRate),
            (.activeEnergyBurned, .kilocalorie(), .cumulativeSum, \.activeKcal),
            (.basalEnergyBurned, .kilocalorie(), .cumulativeSum, \.restingKcal),
        ]
        for (identifier, unit, options, keyPath) in measures {
            do {
                var values = try await fetchDailyStatistics(
                    store: store, identifier: identifier, unit: unit, options: options,
                    start: start, end: end, calendar: calendar
                )
                // Stored as a fraction by Apple Health.
                if identifier == .oxygenSaturation { values = values.mapValues { $0 * 100 } }
                set(values, keyPath)
            } catch {
                try Self.throwIfLocked(error)
            }
        }

        do {
            let samples = try await fetchSamples(store: store, identifier: .basalEnergyBurned, start: start, end: end)
            let byDay = Dictionary(grouping: samples) { LocalDay.key(for: $0.startDate) }
            set(byDay.mapValues { day in
                PhoneSleep.hours(covered: day.map { DateInterval(start: $0.startDate, end: $0.endDate) })
            }, \.restingHours)
        } catch {
            try Self.throwIfLocked(error)
        }

        do {
            // The temperature of a night belongs to the day of waking.
            let samples = try await fetchSamples(store: store, identifier: .appleSleepingWristTemperature, start: start, end: end)
            let byDay = Dictionary(grouping: samples) { LocalDay.key(for: $0.endDate) }
            set(byDay.mapValues { night in
                night.reduce(0) { $0 + $1.quantity.doubleValue(for: .degreeCelsius()) } / Double(night.count)
            }, \.wristTemperature)
        } catch {
            try Self.throwIfLocked(error)
        }

        do {
            let firstDay = LocalDay.key(for: start)
            for (day, night) in try await fetchSleep(store: store, start: start, end: end) where day >= firstDay {
                var value = days[day] ?? PhoneHealthDay(date: day)
                value.asleepMinutes = night.asleepMinutes
                value.deepMinutes = night.deepMinutes
                value.remMinutes = night.remMinutes
                value.coreMinutes = night.coreMinutes
                value.awakeMinutes = night.awakeMinutes
                days[day] = value
            }
        } catch {
            try Self.throwIfLocked(error)
        }

        return days
    }

    private func fetchSamples(
        store: HKHealthStore, identifier: HKQuantityTypeIdentifier, start: Date, end: Date
    ) async throws -> [HKQuantitySample] {
        guard let type = HKQuantityType.quantityType(forIdentifier: identifier) else { return [] }
        let predicate = HKQuery.predicateForSamples(withStart: start, end: end, options: .strictStartDate)
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.quantitySample(type: type, predicate: predicate)],
            sortDescriptors: [SortDescriptor(\.startDate, order: .forward)]
        )
        return try await descriptor.result(for: store)
    }

    private func fetchSleep(store: HKHealthStore, start: Date, end: Date) async throws -> [String: SleepNight] {
        guard let type = HKObjectType.categoryType(forIdentifier: .sleepAnalysis) else { return [:] }
        // The first night of the period began the day before.
        let predicate = HKQuery.predicateForSamples(withStart: start.addingTimeInterval(-86_400), end: end)
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.categorySample(type: type, predicate: predicate)],
            sortDescriptors: [SortDescriptor(\.startDate, order: .forward)]
        )
        let samples = try await descriptor.result(for: store).compactMap { sample -> SleepSample? in
            let stage: SleepStage? = switch HKCategoryValueSleepAnalysis(rawValue: sample.value) {
            case .inBed: .inBed
            case .asleepUnspecified: .asleep
            case .awake: .awake
            case .asleepCore: .core
            case .asleepDeep: .deep
            case .asleepREM: .rem
            default: nil
            }
            return stage.map { SleepSample(stage: $0, start: sample.startDate, end: sample.endDate) }
        }
        return PhoneSleep.days(from: samples)
    }

    /// With the iPhone locked nothing can be read: the values already kept must stay.
    private static func throwIfLocked(_ error: Error) throws {
        if (error as? HKError)?.code == .errorDatabaseInaccessible { throw error }
    }

    // MARK: Types & mapping

    private static func readTypes(for preferences: HealthKitSyncPreferences) -> Set<HKObjectType> {
        var types: Set<HKObjectType> = []
        if preferences.syncWeight, let bodyMass = HKObjectType.quantityType(forIdentifier: .bodyMass) {
            types.insert(bodyMass)
        }
        if preferences.syncSteps {
            if let steps = HKObjectType.quantityType(forIdentifier: .stepCount) { types.insert(steps) }
            if let distance = HKObjectType.quantityType(forIdentifier: .distanceWalkingRunning) { types.insert(distance) }
        }
        if preferences.syncWorkouts {
            types.insert(HKObjectType.workoutType())
            if let steps = HKObjectType.quantityType(forIdentifier: .stepCount) { types.insert(steps) }
            if let activeEnergy = HKObjectType.quantityType(forIdentifier: .activeEnergyBurned) {
                types.insert(activeEnergy)
            }
        }
        if preferences.readsVitals {
            let identifiers: [HKQuantityTypeIdentifier] = [
                .restingHeartRate, .heartRateVariabilitySDNN, .oxygenSaturation, .respiratoryRate,
                .appleSleepingWristTemperature, .activeEnergyBurned, .basalEnergyBurned,
            ]
            for id in identifiers {
                if let type = HKObjectType.quantityType(forIdentifier: id) { types.insert(type) }
            }
            if let sleep = HKObjectType.categoryType(forIdentifier: .sleepAnalysis) { types.insert(sleep) }
        }
        return types
    }

    private static func shareTypes(for preferences: HealthKitSyncPreferences) -> Set<HKSampleType> {
        var types: Set<HKSampleType> = []
        if preferences.syncWeight, let bodyMass = HKObjectType.quantityType(forIdentifier: .bodyMass) {
            types.insert(bodyMass)
        }
        if preferences.syncNutrition {
            let dietary: [HKQuantityTypeIdentifier] = [
                .dietaryEnergyConsumed,
                .dietaryProtein,
                .dietaryCarbohydrates,
                .dietaryFatTotal,
            ]
            for id in dietary {
                if let type = HKObjectType.quantityType(forIdentifier: id) { types.insert(type) }
            }
        }
        return types
    }

    private static func whoopSportId(for activity: HKWorkoutActivityType) -> Int {
        switch activity {
        case .running, .trackAndField: return 0
        case .cycling, .handCycling: return 1
        case .basketball: return 16
        case .rowing: return 17
        case .swimming, .waterFitness: return 33
        case .tennis, .tableTennis, .badminton, .squash, .racquetball, .pickleball: return 34
        case .boxing, .kickboxing, .martialArts: return 39
        case .functionalStrengthTraining, .coreTraining: return 43
        case .yoga, .pilates, .flexibility, .barre: return 44
        case .traditionalStrengthTraining: return 45
        case .crossTraining, .mixedCardio: return 48
        case .hiking, .climbing: return 52
        case .walking: return 63
        case .mindAndBody: return 70
        case .highIntensityIntervalTraining: return 96
        default: return 71
        }
    }

    private static func syncVersion() -> NSNumber {
        NSNumber(value: Int64(Date().timeIntervalSince1970 * 1000))
    }

    private static func mapError(_ error: Error) -> HealthKitError {
        if let hk = error as? HealthKitError { return hk }
        let nsError = error as NSError
        let message = nsError.localizedDescription
        if message.localizedCaseInsensitiveContains("entitlement") {
            return .missingEntitlement
        }
        if nsError.domain == HKErrorDomain, nsError.code == HKError.errorAuthorizationDenied.rawValue {
            return .authorizationDenied
        }
        return .failed(message)
    }
}
