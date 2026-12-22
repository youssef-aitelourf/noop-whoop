import Foundation
import XCTest
@testable import NoopCore

final class LocalizationTests: XCTestCase {
    private func inEnglish<T>(_ body: () throws -> T) rethrows -> T {
        try AppLanguage.$override.withValue(.english, operation: body)
    }

    private var snapshot: DashboardSnapshot {
        NoopAnalyticsEngine.buildSnapshot(
            dataset: SyntheticWhoopGenerator.generate(scenario: .balanced, seed: 42).dataset,
            journal: [:],
            scenario: .balanced
        )
    }

    // MARK: Catalogs

    func testEveryCatalogKeyHasEnglish() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().appending(path: "../../../..").standardizedFileURL
        let catalogs = [
            "Noop/Resources/Localizable.xcstrings",
            "Noop/Resources/InfoPlist.xcstrings",
            "Packages/NoopCore/Sources/NoopCore/Resources/Localizable.xcstrings",
        ]
        for path in catalogs {
            let data = try Data(contentsOf: root.appending(path: path))
            let catalog = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
            let strings = try XCTUnwrap(catalog["strings"] as? [String: [String: Any]])
            XCTAssertFalse(strings.isEmpty, path)
            let missing = strings.filter { ($0.value["localizations"] as? [String: Any])?["en"] == nil }.keys
            XCTAssertEqual(Array(missing), [], path)
        }
    }

    // MARK: Names

    func testNamesFollowTheLanguageAndStoredValuesDoNot() {
        let target = NoopAnalyticsEngine.strainTarget(for: 90)
        let sport = WhoopSports.meta(for: 0)

        XCTAssertEqual(RecoveryZone.green.label, "Zone Verte")
        XCTAssertEqual(sport.localizedName, "Course à pied")

        inEnglish {
            XCTAssertEqual(RecoveryZone.green.label, "Green zone")
            XCTAssertEqual(StrapConnectionState.disconnected.label, "Disconnected")
            XCTAssertEqual(HabitKey.alcohol.label, "Alcohol")
            XCTAssertEqual(AiProvider.auto.displayName, "Auto-detect")
            XCTAssertEqual(sport.localizedName, "Running")
            XCTAssertEqual(target.label, "All out / Peak")
            XCTAssertEqual(target.labelFr, "All Out / Pic")
        }
    }

    // MARK: Coach

    func testSystemPromptAsksForTheAppLanguage() {
        let service = NoopCoachService()
        let snapshot = snapshot

        let french = service.buildSystemPrompt(snapshot: snapshot, selectedDate: snapshot.latestDay.date)
        XCTAssertTrue(french.contains("Réponds exclusivement en français"))

        inEnglish {
            let english = service.buildSystemPrompt(snapshot: snapshot, selectedDate: snapshot.latestDay.date)
            XCTAssertTrue(english.contains("Answer only in English"))
            XCTAssertTrue(english.contains("=== SELECTED DAY (\(snapshot.latestDay.date)) ==="))
            XCTAssertFalse(english.contains("français"))
            XCTAssertFalse(english.contains("Séance"))
        }
    }

    func testLocalEngineAnswersInEnglish() async {
        let service = NoopCoachService()
        let snapshot = snapshot
        let questions = [
            ("What time should I go to bed tonight?", "Sleep & bedtime analysis"),
            ("Which session do you suggest today?", "Training & Strain plan"),
            ("Am I showing signs of overtraining?", "HRV, resting HR & Health Monitor analysis"),
            ("Give me a recovery check for today", "Physiological check for"),
        ]
        await AppLanguage.$override.withValue(.english) {
            for (question, heading) in questions {
                let reply = await service.reply(
                    userMessage: question, history: [], snapshot: snapshot,
                    selectedDate: snapshot.latestDay.date, apiKey: nil
                )
                XCTAssertTrue(reply.content.contains(heading), "\(question): \(reply.content.prefix(120))")
            }
        }
    }

    // MARK: Server messages

    func testKnownServerMessagesAreTranslated() {
        let known = NoopServerError.refused(status: 404, message: "Aliment introuvable.")
        let period = NoopServerError.refused(status: 422, message: "Choisis une période de 1 à 92 jours.")
        let unknown = NoopServerError.refused(status: 422, message: "Message nouveau.")

        XCTAssertEqual(known.errorDescription, "Aliment introuvable.")
        inEnglish {
            XCTAssertEqual(known.errorDescription, "Food not found.")
            XCTAssertEqual(period.errorDescription, "Choose a period of 1 to 92 days.")
            XCTAssertEqual(unknown.errorDescription, "Message nouveau.")
            XCTAssertEqual(
                NoopServerError.unauthorized("E-mail ou mot de passe incorrect.").errorDescription,
                "Wrong email or password."
            )
        }
    }

    // MARK: Setting

    func testLanguagePreferenceIsStoredAndCleared() throws {
        let domain = "noop.tests.language"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: domain))
        defer { defaults.removePersistentDomain(forName: domain) }

        XCTAssertEqual(LanguagePreference.stored(in: defaults, domain: domain), .system)
        LanguagePreference.english.store(in: defaults)
        XCTAssertEqual(LanguagePreference.stored(in: defaults, domain: domain), .english)
        LanguagePreference.french.store(in: defaults)
        XCTAssertEqual(LanguagePreference.stored(in: defaults, domain: domain), .french)
        LanguagePreference.system.store(in: defaults)
        XCTAssertEqual(LanguagePreference.stored(in: defaults, domain: domain), .system)
    }

    // MARK: Raw .xcstrings fallback (SwiftPM on Xcode 26.x)

    func testUncompiledCatalogFallbackMatchesStringsAndFormats() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().appending(path: "../../../..").standardizedFileURL
        let data = try Data(contentsOf: root.appending(path: "Packages/NoopCore/Sources/NoopCore/Resources/Localizable.xcstrings"))
        let catalog = try XCTUnwrap(CoreStringCatalog(data: data))

        XCTAssertEqual(catalog.translate("Zone Verte", language: .english), "Green zone")
        XCTAssertEqual(
            catalog.translate("Deload, sommeil réparateur, récupérations 75–95%", language: .english),
            "Deload, restorative sleep, recoveries of 75–95%"
        )
        let days = 92
        XCTAssertEqual(
            catalog.translate("Choisis une période de 1 à \(days) jours.", language: .english),
            "Choose a period of 1 to 92 days."
        )
        let code: Int32 = 19
        let message = "constraint"
        XCTAssertEqual(
            catalog.translate("Erreur d'exécution SQLite (\(code)) : \(message)", language: .english),
            "SQLite execution error (19): constraint"
        )
        let label = "Alcohol"
        let recText = "-4.0"
        let hrvText = "-6.0"
        XCTAssertEqual(
            catalog.translate("\(label) (\(recText)% Recovery, \(hrvText) ms VFC)", language: .english),
            "Alcohol (-4.0% Recovery, -6.0 ms HRV)"
        )
    }
}
