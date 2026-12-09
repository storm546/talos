import Foundation
import XCTest
@testable import TalosCore

final class FoodBarcodeTests: XCTestCase {
    func testDigitsMatchAndroidAndServerContract() {
        for code in ["01234567", "012345678901", "3801234567890", "01234567890123"] {
            XCTAssertTrue(FoodBarcode.isValid(code))
        }
        for code in ["1234567", "012345678901234", "1234567/", " 12345678", "1234567８"] {
            XCTAssertFalse(FoodBarcode.isValid(code))
        }
        XCTAssertEqual(FoodBarcode.capturedDigits("0012345678905", isEAN13: true), "012345678905")
        XCTAssertEqual(FoodBarcode.capturedDigits("3801234567890", isEAN13: true), "3801234567890")
        XCTAssertEqual(FoodBarcode.capturedDigits("01234567", isEAN13: false), "01234567")
        XCTAssertNil(FoodBarcode.capturedDigits("scan:3801234567890", isEAN13: true))
    }

    func testPrivateFoodPayloadKeepsOwnershipServerSide() throws {
        let draft = try XCTUnwrap(makeDraft(serving: "Package", grams: 80))
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: draft.payload()) as? [String: Any])
        XCTAssertEqual(Set(json.keys), ["barcode", "name_bg", "name_en", "brand", "kcal", "protein_g",
                                        "carbs_g", "fat_g", "fibre_g", "servings"])
        XCTAssertEqual(json["barcode"] as? String, "012345678905")
        XCTAssertEqual(json["name_bg"] as? String, "Овес")
        XCTAssertEqual(json["protein_g"] as? Double, 11)
        let servings = try XCTUnwrap(json["servings"] as? [[String: Any]])
        XCTAssertEqual(servings.compactMap { $0["label"] as? String }, ["100 g", "Package"])
        XCTAssertEqual(servings.compactMap { $0["grams"] as? Double }, [100, 80])
        XCTAssertNil(makeDraft(serving: "Package", grams: nil))
        XCTAssertNil(makeDraft(serving: "", grams: 80))
        XCTAssertNil(makeDraft(serving: "Package", grams: 5001))
    }

    private func makeDraft(serving: String, grams: Double?) -> FoodBarcode.NewFood? {
        FoodBarcode.NewFood(barcode: "012345678905", name: " Овес ", englishName: "Oats", brand: "",
                           kcal: 342, protein: 11, carbs: 55, fat: 4, fibre: 7, serving: serving, servingGrams: grams)
    }
}
