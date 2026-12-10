import Foundation
import XCTest
@testable import TalosCore

final class ExerciseGuideTests: XCTestCase {
    private func json(_ values: [String]) -> String {
        "[\(values.map { "\"\($0)\"" }.joined(separator: ","))]"
    }

    private func entry(_ name: String, _ nameEn: String, movement: String = "squat", primary: [String] = ["quads"],
                       required: [String] = []) -> String {
        let text = #"{"setup":"s","steps":["a"],"mistakes":["m"],"easier":"e","harder":"h"}"#
        return #"""
        {"muscles_primary":\#(json(primary)),"muscles_secondary":[],"equipment":"x","measure":"reps",
         "name_en":"\#(nameEn)","cues_bg":["бг"],"cues_en":[],"name":"\#(name)","movement":"\#(movement)",
         "required":\#(json(required)),"diagram":null,"guide":{"en":\#(text),"bg":\#(text)}}
        """#
    }

    private func library(_ rows: [String]) throws -> ExerciseGuideLibrary {
        try ExerciseGuideLibrary(data: Data("[\(rows.joined(separator: ","))]".utf8))
    }

    func testSharedAndroidAssetDecodesWithUniqueBilingualNames() throws {
        let asset = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("app/src/main/assets/exercise-guides.json")
        let library = try ExerciseGuideLibrary(data: Data(contentsOf: asset))
        XCTAssertEqual(library.entries.count, 81)
        let squat = try XCTUnwrap(library.guide(named: "Back squat"))
        XCTAssertEqual(library.guide(named: "Клякане със щанга"), squat)
        XCTAssertEqual(squat.title(language: "en"), "Back squat")
        XCTAssertEqual(squat.title(language: "bg"), "Клякане със щанга")
        XCTAssertEqual(squat.instructions(language: "en").steps.count, 5)
        XCTAssertFalse(squat.instructions(language: "bg").setup.isEmpty)
        XCTAssertEqual(squat.cues(language: "en").first, "Keep the whole foot grounded.")
        XCTAssertLessThanOrEqual(library.alternatives(to: squat).count, 3)
    }

    func testDuplicateIdentifiersAreInvalid() {
        XCTAssertThrowsError(try library([entry("А", "A"), entry("А", "B")]))
        XCTAssertThrowsError(try library([entry("А", "A"), entry("Б", "A")]))
        XCTAssertThrowsError(try library([entry("А", "A"), entry("A", "B")]))
    }

    func testCuesFallBackToOtherLanguage() throws {
        let guide = try XCTUnwrap(library([entry("А", "A")]).guide(named: "A"))
        XCTAssertEqual(guide.cues(language: "en"), ["бг"])
    }

    func testAlternativesMatchMovementMuscleKitAndRanking() throws {
        let library = try library([
            entry("src", "Src", primary: ["quads", "glutes"], required: ["barbell", "rack"]),
            entry("one", "One", primary: ["quads"], required: []),
            entry("two", "Two", primary: ["quads", "glutes"], required: ["barbell", "rack", "bench"]),
            entry("two-lean", "TwoLean", primary: ["glutes", "quads"], required: ["barbell"]),
            entry("other-move", "Other", movement: "lunge", primary: ["quads"]),
            entry("other-muscle", "Muscle", primary: ["calves"]),
            entry("tie", "Tie", primary: ["quads"], required: []),
        ])
        let src = try XCTUnwrap(library.guide(named: "Src"))
        XCTAssertEqual(library.alternatives(to: src, availableEquipment: nil).map(\.name), ["two-lean", "two", "one"])
        XCTAssertEqual(library.alternatives(to: src, availableEquipment: []).map(\.name), ["one", "tie"])
        XCTAssertEqual(library.alternatives(to: src, availableEquipment: ["barbell"]).map(\.name), ["two-lean", "one", "tie"])
    }
}
