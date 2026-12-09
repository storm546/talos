import UIKit
import XCTest
@testable import Talos

final class FoodNutritionLabelReaderTests: XCTestCase {
    @MainActor
    func testOnDeviceVisionReadsSyntheticNutritionLabel() async throws {
        let rows = [
            ["Nutrition facts", "Per 100 g"],
            ["Energy", "240 kcal"],
            ["Fat", "8.5 g"],
            ["Carbohydrates", "35 g"],
            ["Protein", "6 g"],
        ]
        let size = CGSize(width: 940, height: 500)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let font = UIFont.systemFont(ofSize: 48, weight: .medium)
        let bytes = UIGraphicsImageRenderer(size: size, format: format).jpegData(withCompressionQuality: 1) { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            for (row, cells) in rows.enumerated() {
                for (column, text) in cells.enumerated() {
                    let rect = CGRect(x: 48 + column * 550, y: 30 + row * 90, width: 540, height: 64)
                    (text as NSString).draw(in: rect, withAttributes: [.font: font, .foregroundColor: UIColor.black])
                }
            }
        }
        let label = try await FoodNutritionLabelReader.read(bytes, prefersBulgarian: false)
        XCTAssertEqual(label.basis, .per100Grams)
        XCTAssertEqual(label.kcal, 240)
        XCTAssertEqual(label.fat, 8.5)
        XCTAssertEqual(label.carbs, 35)
        XCTAssertEqual(label.protein, 6)
    }
}
