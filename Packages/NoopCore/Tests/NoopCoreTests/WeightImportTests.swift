import XCTest
@testable import NoopCore

/// Made-up weigh-ins.
final class WeightImportTests: XCTestCase {
    private func read(_ text: String) -> WeightImport {
        WeightLog.readCSV(text, today: "2026-12-25")
    }

    private func entry(_ date: String, _ kilograms: Double) -> WeightEntry {
        WeightEntry(date: date, kilograms: kilograms)
    }

    func testOnlyTheDateAndWeightColumnsCount() {
        let file = """
        Date,Poids,Notes,,
        03/02/2025,70,"Après, le sport.",,
        04/02/2025,"70,5",,,Remarque: 100g
        05/02/2025,69.8,"Sur deux
        lignes, avec ""guillemets""\",x,
        """
        XCTAssertEqual(read(file), WeightImport(entries: [
            entry("2025-02-03", 70), entry("2025-02-04", 70.5), entry("2025-02-05", 69.8),
        ], unreadableLines: 0))
    }

    func testSemicolonsCRLFAndByteOrderMark() {
        let file = "\u{FEFF}Date;Poids (kg), matin\r\n03/02/2025;70,5\r\n\r\n;;\r\n04/02/2025;71\r\n"
        XCTAssertEqual(read(file), WeightImport(entries: [
            entry("2025-02-03", 70.5), entry("2025-02-04", 71),
        ], unreadableLines: 0))
    }

    func testWithoutHeaderOrFinalNewline() {
        XCTAssertEqual(read("03/02/2025;70,5").entries, [entry("2025-02-03", 70.5)])
        XCTAssertEqual(read("\"03/02/2025\",\"70,5\"").entries, [entry("2025-02-03", 70.5)])
    }

    func testAcceptedDates() {
        let file = "03/02/2025,70\n04/02/25,71\n2025-02-05,72\n6/2/2025,73"
        XCTAssertEqual(read(file).entries.map(\.date), ["2025-02-03", "2025-02-04", "2025-02-05", "2025-02-06"])
    }

    func testRefusedLinesAreCounted() {
        let file = """
        Date,Poids
        31/02/2025,70
        02/13/2025,70
        26/12/2026,70
        2025/02/03,70
        03-02-2025,70
        03/02/2025,
        03/02/2025,12
        ,70
        total,70
        25/12/2026,70
        """
        XCTAssertEqual(read(file), WeightImport(entries: [entry("2026-12-25", 70)], unreadableLines: 9))
    }

    func testTheLastLineOfADayWinsAndDaysAreSorted() {
        let file = "05/02/2025,70\n03/02/2025,71\n05/02/2025,72"
        XCTAssertEqual(read(file).entries, [entry("2025-02-03", 71), entry("2025-02-05", 72)])
    }

    func testAQuoteNeverClosedDoesNotHideTheLinesAfterIt() {
        let result = read("03/02/2025,70,\"oubli\n04/02/2025,71\n05/02/2025,72\n")
        XCTAssertEqual(result.entries, [entry("2025-02-03", 70)])
        XCTAssertEqual(result.unreadableLines, 2)
    }

    func testNothingToRead() {
        XCTAssertEqual(read(""), WeightImport(entries: [], unreadableLines: 0))
        XCTAssertEqual(read("Date,Poids\n"), WeightImport(entries: [], unreadableLines: 0))
    }

    func testDaysAlreadyWeighedAreLeftAsTheyAre() {
        let existing = [entry("2025-02-04", 80)]
        let imported = [entry("2025-02-03", 70), entry("2025-02-04", 71)]
        XCTAssertEqual(WeightLog.additions(imported, to: existing), [entry("2025-02-03", 70)])
        XCTAssertEqual(WeightLog.additions(existing, to: existing), [])
    }
}
