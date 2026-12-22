import XCTest
@testable import NoopCore

final class NutritionLabelTests: XCTestCase {
    private func assert(
        _ label: NutritionLabel, kcal: Double?, protein: Double?, netCarbs: Double?, fat: Double?,
        per100ml: Bool?, file: StaticString = #filePath, line: UInt = #line
    ) {
        XCTAssertEqual(label.kcal, kcal, "kcal", file: file, line: line)
        XCTAssertEqual(label.protein, protein, "protein", file: file, line: line)
        XCTAssertEqual(label.netCarbs, netCarbs, "netCarbs", file: file, line: line)
        XCTAssertEqual(label.fat, fat, "fat", file: file, line: line)
        XCTAssertEqual(label.isPer100ml, per100ml, "isPer100ml", file: file, line: line)
    }

    func testFrenchSpreadPer100g() {
        let label = NutritionLabelReader.read([
            "Valeurs nutritionnelles moyennes pour 100 g",
            "Énergie 2 255 kJ / 539 kcal",
            "Matières grasses 30,9 g",
            "dont acides gras saturés 10,6 g",
            "Glucides 57,5 g",
            "dont sucres 56,3 g",
            "Protéines 6,3 g",
            "Sel 0,107 g",
        ])
        assert(label, kcal: 539, protein: 6.3, netCarbs: 57.5, fat: 30.9, per100ml: false)
    }

    func testTwoColumnsWithPortionFirst() {
        let label = NutritionLabelReader.read([
            "Par portion (30 g)\tPour 100 g",
            "Énergie\t632 kJ / 151 kcal\t2108 kJ / 504 kcal",
            "Matières grasses\t7,5 g\t25 g",
            "dont acides gras saturés\t3,1 g\t10,3 g",
            "Glucides\t18 g\t60 g",
            "dont sucres\t9 g\t30 g",
            "Protéines\t2,4 g\t8 g",
        ])
        assert(label, kcal: 504, protein: 8, netCarbs: 60, fat: 25, per100ml: false)
    }

    func testTwoColumnsWithHundredGramsFirstAndReferenceIntake() {
        let label = NutritionLabelReader.read([
            "Pour 100 g\tPar pot (125 g)\t% AR*",
            "Energie 264 kJ 63 kcal\t330 kJ 79 kcal\t4 %",
            "Matières grasses 1,0 g\t1,3 g\t2 %",
            "Glucides 8,2 g\t10,3 g\t4 %",
            "Protéines 5,2 g\t6,5 g\t13 %",
            "*Apport de référence pour un adulte-type (8 400 kJ / 2 000 kcal)",
        ])
        assert(label, kcal: 63, protein: 5.2, netCarbs: 8.2, fat: 1, per100ml: false)
    }

    func testDrinkPer100ml() {
        let label = NutritionLabelReader.read([
            "INFORMATIONS NUTRITIONNELLES POUR 100 ML",
            "Énergie 180 kJ/42 kcal",
            "Matières grasses 0 g",
            "Glucides 10,6 g",
            "dont sucres 10,6 g",
            "Protéines <0,5 g",
        ])
        assert(label, kcal: 42, protein: 0.5, netCarbs: 10.6, fat: 0, per100ml: true)
    }

    func testEnglishLabel() {
        let label = NutritionLabelReader.read([
            "Nutrition Information per 100g",
            "Energy 1,550 kJ / 370 kcal",
            "Fat 7.0g",
            "of which saturates 1.3g",
            "Carbohydrate 60g",
            "of which sugars 1.0g",
            "Fibre 9.0g",
            "Protein 11g",
        ])
        assert(label, kcal: 370, protein: 11, netCarbs: 60, fat: 7, per100ml: false)
    }

    func testEnergyInKilojoulesOnly() {
        let label = NutritionLabelReader.read([
            "Pour 100 g",
            "Énergie 1 046 kJ",
            "Protéines 12 g",
        ])
        assert(label, kcal: 250, protein: 12, netCarbs: nil, fat: nil, per100ml: false)
    }

    func testValuesOnTheFollowingLineWithoutAccents() {
        let label = NutritionLabelReader.read([
            "Valeur energetique",
            "1500 kJ",
            "358 kcal",
            "Matieres grasses (g)",
            "2,1",
            "Glucides",
            "71 g",
            "Proteines",
            "12,5 g",
        ])
        assert(label, kcal: 358, protein: 12.5, netCarbs: 71, fat: 2.1, per100ml: nil)
    }

    func testNoiseIsIgnored() {
        let label = NutritionLabelReader.read([
            "BISCUITS AU BEURRE",
            "30 % de matières grasses en moins",
            "Ingrédients : farine de blé 62 %, sucre, beurre 12 %",
            "A consommer de préférence avant le 12/2027",
            "3 250390 000000",
            "Poids net : 200 g",
        ])
        assert(label, kcal: nil, protein: nil, netCarbs: nil, fat: nil, per100ml: nil)
    }

    func testLinearLabelOnOneLine() {
        let label = NutritionLabelReader.read([
            "Pour 100 g : énergie 1700 kJ (406 kcal), matières grasses 18 g (dont acides gras saturés 2 g),",
            "glucides 52 g (dont sucres 4 g), protéines 7 g, sel 1 g.",
        ])
        assert(label, kcal: 406, protein: 7, netCarbs: 52, fat: 18, per100ml: false)
    }

    func testImpossibleValuesAreRejected() {
        let label = NutritionLabelReader.read([
            "Énergie 5390 kcal",
            "Matières grasses 309 g",
            "Glucides 575 g",
            "Protéines 6,3 g",
        ])
        assert(label, kcal: nil, protein: 6.3, netCarbs: nil, fat: nil, per100ml: nil)
    }

    func testMissingColumnValueStaysNil() {
        let label = NutritionLabelReader.read([
            "Pour 30 g\tPour 100 g",
            "Matières grasses\t7,5 g",
            "Protéines\t2,4 g\t8 g",
        ])
        assert(label, kcal: nil, protein: 8, netCarbs: nil, fat: nil, per100ml: false)
    }

    func testBilingualNamesAndSaturatedFat() {
        let label = NutritionLabelReader.read([
            "per 100 ml / pour 100 ml",
            "Saturated fat 1.1 g",
            "Fat / Matières grasses 1.6 g",
            "Carbohydrate / Glucides 4.8 g",
            "Protein / Protéines 3.3 g",
            "Energy (kJ/kcal) 195/46",
        ])
        assert(label, kcal: 46, protein: 3.3, netCarbs: 4.8, fat: 1.6, per100ml: true)
    }

    func testAMisreadColumnNeverGivesAWrongEnergy() {
        let header = "Valeurs nutritionnelles moyennes Par portion (30 g) Pour 100 g"
        let energy = "Énergie 576 kJ / 137 kca|920 kJ / 457 kcal"
        let label = NutritionLabelReader.read([
            header, energy, "Matières grasses 5,1 g 17 g", "Glucides 18,6 g 62 g", "Protéines 3,0 g 10 g",
        ])
        XCTAssertEqual(label.kcal, 457)
        // Without the macros, nothing tells which column the remaining figure belongs to.
        XCTAssertNil(NutritionLabelReader.read([header, energy]).kcal)
    }
}
