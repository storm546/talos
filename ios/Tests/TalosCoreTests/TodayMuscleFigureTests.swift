import XCTest
@testable import TalosCore

final class TodayMuscleFigureTests: XCTestCase {
    private func figure(_ json: String) throws -> TodayMuscleFigure {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(TodayMuscleFigure.self, from: Data(json.utf8))
    }

    func testThresholdsAndExposure() {
        func level(_ direct: Int, _ assisting: Int = 0) -> Int { TodayMuscleFigure.Muscle(id: "chest", direct: direct, assisting: assisting).level }
        XCTAssertEqual([level(0), level(1), level(4), level(5), level(9), level(10), level(20), level(21)], [0, 1, 1, 2, 2, 3, 3, 4])
        XCTAssertEqual(level(3, 4), 2)
        XCTAssertEqual(TodayMuscleFigure.Muscle(id: "chest", direct: 3, assisting: 3).exposure, 4.5)
    }

    func testRegionsUseWorstLevelAndSide() throws {
        let f = try figure("""
        {"sex":"female","sets":{"front_delts":2,"rear_delts":12,"side_delts":1,"glutes":1},
         "assisting_sets":{"abductors":30,"front_delts":4}}
        """)
        XCTAssertEqual(f.sex, "female")
        XCTAssertEqual(f.level(region: "deltoids", back: false), 1)  // front 2 + 4 * 0.5 = 4, side 1; rear hidden
        XCTAssertEqual(f.level(region: "deltoids", back: true), 3)   // rear 12; front hidden
        XCTAssertEqual(f.level(region: "gluteal", back: true), 3)    // abductors 15 beats glutes 1
    }

    func testMusclesListAllInRegionMostExposedFirst() throws {
        let f = try figure(#"{"sets":{"glutes":1},"assisting_sets":{"abductors":8}}"#)
        XCTAssertEqual(f.muscles(region: "gluteal", back: true).map(\.id), ["abductors", "glutes"])
        XCTAssertEqual(f.muscles(region: "deltoids", back: true).map(\.id).sorted(), ["rear_delts", "side_delts"])
        XCTAssertEqual(f.muscles(region: "deltoids", back: false).map(\.id).sorted(), ["front_delts", "side_delts"])
        XCTAssertEqual(f.muscles(region: "neck", back: false).first?.level, 0)
        XCTAssertTrue(f.muscles(region: "nonsense", back: false).isEmpty)
    }

    func testDropsMalformedAndUnsupportedValues() throws {
        let f = try figure(#"""
        {"sets":{"chest":-3,"biceps":"x","quads":2,"wings":9},"assisting_sets":{"triceps":0,"calves":-1},
         "exercises":{"quads":[{"name":"Squat","name_en":"Squat EN"},{"name":""},{"nope":1},{"name":"Lunge","name_en":null}],"wings":[{"name":"X"}]}}
        """#)
        XCTAssertEqual(f.muscles.map(\.id), ["quads"])
        XCTAssertEqual(f.muscles[0].direct, 2)
        XCTAssertEqual(f.muscles[0].exercises, [.init(name: "Squat", nameEn: "Squat EN"), .init(name: "Lunge", nameEn: nil)])
        XCTAssertEqual(try figure("[]").muscles.count, 0)
    }

    func testSummaryDecodesFigure() throws {
        let json = #"{"day":"2026-01-01","findings":[],"figure":{"sex":"male","sets":{"front_delts":2},"extra":1,"exercises":{}}}"#
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let summary = try decoder.decode(TodaySummary.self, from: Data(json.utf8))
        XCTAssertEqual(summary.figure?.muscles.map(\.id), ["front_delts"])
    }
}
