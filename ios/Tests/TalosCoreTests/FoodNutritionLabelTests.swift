import Foundation
import XCTest
@testable import TalosCore

final class FoodNutritionLabelTests: XCTestCase, @unchecked Sendable {
    func testReadsBulgarianDecimalsAndPairsValuesWithHundredGramHeading() throws {
        let label = FoodNutritionLabel.read(rows: [
            "Хранителни стойности | На порция | На 100 г",
            "Енергийна стойност | 334 kJ / 80 kcal | 1 674 kJ / 400 kcal",
            "Мазнини | 2,1 г | 10,5 г",
            "от които наситени мастни киселини | 1,1 г | 5,5 г",
            "Въглехидрати | 11,2 г | 56 г",
            "от които захари | 2,2 г | 11 г",
            "Белтъчини | 2,6 г | 13 г",
        ])
        XCTAssertEqual(label.basis, .per100Grams)
        XCTAssertEqual(label.kcal, 400)
        XCTAssertEqual(label.protein, 13)
        XCTAssertEqual(label.carbs, 56)
        XCTAssertEqual(label.fat, 10.5)
        let portion = try XCTUnwrap(label.portion(amount: 20))
        XCTAssertEqual(portion.kcal, 80)
        XCTAssertEqual(portion.protein, 2.6)
        XCTAssertEqual(portion.carbs, 11.2)
        XCTAssertEqual(portion.fat, 2.1)
    }

    func testServingLabelAndDailyValuePercentages() throws {
        let label = FoodNutritionLabel.read(rows: [
            "Amount per serving", "Calories 230", "Total Fat 8g 10%", "Saturated Fat 1g 5%",
            "Total Carbohydrate 37g 13%", "Protein 3g",
        ])
        XCTAssertEqual(label.basis, .perServing)
        let portion = try XCTUnwrap(label.portion(amount: 0.5))
        XCTAssertEqual(portion.kcal, 115)
        XCTAssertEqual(portion.protein, 1.5)
        XCTAssertEqual(portion.carbs, 18.5)
        XCTAssertEqual(portion.fat, 4)
    }

    func testMillilitersAndEnergyUnitConversion() throws {
        let label = FoodNutritionLabel.read(rows: ["Per 100 mL", "Energy 418.4 kJ", "Fat 0 g", "Carbohydrates 25 g", "Protein 0 g"])
        XCTAssertEqual(label.basis, .per100Milliliters)
        XCTAssertEqual(try XCTUnwrap(label.kcal), 100, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(label.portion(amount: 175)).kcal, 175)
    }

    func testUncertainMeasurementsStayBlankAndNeverCreateAValidPortion() {
        let label = FoodNutritionLabel.read(rows: [
            "Net weight 100 g", "Fat < 0.5 g", "Fat 40 mg", "Carbohydrates 5 10", "Protein 8 g", "Protein 6 g",
            "Energy 150", "Saturates 1 g", "Sugars 2 g",
        ])
        XCTAssertNil(label.basis)
        XCTAssertFalse(label.hasValues)
        XCTAssertNil(label.portion(amount: 10))
        let zero = FoodNutritionLabel(basis: .per100Milliliters, kcal: 0, protein: 0, carbs: 0, fat: 0)
        XCTAssertEqual(zero.portion(amount: 200)?.kcal, 0)
        XCTAssertNil(zero.portion(amount: 0))
        XCTAssertNil(zero.portion(amount: 5_001))
        let exceedsLogLimit = FoodNutritionLabel(basis: .per100Grams, kcal: 450, protein: 0, carbs: 15, fat: 30)
        XCTAssertNil(exceedsLogLimit.portion(amount: 5_000))
    }

    @MainActor
    func testOnlyLabelOptInCanQueueZeroEnergyUsingExistingDiaryBody() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let queue = FoodLogQueue { _ in url }
        let session = ClubSession(server: URL(string: "https://club.example")!,
                                  user: ClubUser(id: 5, name: "Fixture athlete", role: "athlete", clubId: 1), token: "token")
        XCTAssertThrowsError(try queue.enqueueQuick(day: "2026-12-09", meal: .snack, label: "Water", kcal: 0,
                                                    protein: 0, carbs: 0, fat: 0, for: session))
        let entry = try queue.enqueueQuick(day: "2026-12-09", meal: .snack, label: "Water (100 mL) · From label",
                                           kcal: 0, protein: 0, carbs: 0, fat: 0, allowZeroEnergy: true, for: session)
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: entry.body) as? [String: Any])
        XCTAssertEqual(Set(body.keys), ["client_id", "day", "meal", "label", "kcal", "protein_g", "carbs_g", "fat_g"])
        XCTAssertEqual(body["kcal"] as? Double, 0)
        XCTAssertEqual(try queue.entries(for: session).first?.id, entry.id)
    }
}
