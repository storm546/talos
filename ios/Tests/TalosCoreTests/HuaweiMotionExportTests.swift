import Foundation
import XCTest
@testable import TalosCore

final class HuaweiMotionExportTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private func parse(_ text: String) throws -> HuaweiMotionExport.Result {
        try HuaweiMotionExport.parse(Data(text.utf8), now: now)
    }

    func testTopLevelArray() throws {
        let result = try parse(#"[{"startTime":1799990000000,"totalTime":1800000,"sportType":2,"detailData":"gps"}]"#)
        let workout = try XCTUnwrap(result.workouts.first)
        XCTAssertEqual(workout.duration, 1_800)
        XCTAssertEqual(workout.source.name, "Huawei Health")
        XCTAssertEqual(workout.activity, 3_000)
    }

    func testOldRecordDayGroupsAndNewSummaryStringGiveSameID() throws {
        let old = try parse(#"[{"recordDay":20261201,"motionPathData":[{"startTime":1799990000000,"totalTime":1800000,"sportType":2}]},{"recordDay":20261202,"motionPathData":[{"startTime":1799900000000,"totalTime":600000}]}]"#)
        XCTAssertEqual(old.workouts.count, 2)
        let new = try parse(#"[{"startTime":1799990000000,"summaryData":"{\"totalTime\":1800000,\"sportType\":9}"}]"#)
        XCTAssertEqual(new.workouts.first?.id, old.workouts.last { $0.duration == 1_800 }?.id)
    }

    func testDeduplicatesAndSkipsAmbiguousStart() throws {
        let same = try parse(#"[{"startTime":1799990000000,"totalTime":1800000},{"startTime":1799990000500,"totalTime":1800400}]"#)
        XCTAssertEqual(same.workouts.count, 1)
        let clash = try parse(#"[{"startTime":1799990000000,"totalTime":1800000},{"startTime":1799990000000,"totalTime":900000},{"startTime":1799900000000,"totalTime":600000}]"#)
        XCTAssertEqual(clash.workouts.count, 1)
        XCTAssertEqual(clash.skipped, 2)
    }

    func testHealthyFailures() throws {
        XCTAssertThrowsError(try parse("nope")) { XCTAssertEqual($0 as? HuaweiMotionExport.ParseError, .notJSON) }
        XCTAssertThrowsError(try parse(#"{"a":1}"#)) { XCTAssertEqual($0 as? HuaweiMotionExport.ParseError, .unrecognized) }
        XCTAssertThrowsError(try parse("[]")) { XCTAssertEqual($0 as? HuaweiMotionExport.ParseError, .unrecognized) }
        for bad in [#"{"startTime":1799990000000,"totalTime":1000}"#,          // too short
                    #"{"startTime":1799990000000,"totalTime":99999999999}"#,   // huge
                    #"{"startTime":-5,"totalTime":1800000}"#,
                    #"{"startTime":1799999999000,"totalTime":1800000}"#,       // ends in the future
                    #"{"startTime":"x","totalTime":1800000}"#,
                    #"{"summaryData":"{broken","startTime":1799990000000}"#] {
            XCTAssertThrowsError(try parse("[\(bad)]"), bad) {
                XCTAssertEqual($0 as? HuaweiMotionExport.ParseError, .nothingUsable)
            }
        }
        let big = Data(count: HuaweiMotionExport.maxBytes + 1)
        XCTAssertThrowsError(try HuaweiMotionExport.parse(big)) {
            XCTAssertEqual($0 as? HuaweiMotionExport.ParseError, .tooLarge)
        }
    }

    func testValidRecordSurvivesInvalidNeighbour() throws {
        let result = try parse(#"[{"startTime":1,"totalTime":1},{"startTime":1799990000000,"totalTime":1800000}]"#)
        XCTAssertEqual(result.workouts.count, 1)
        XCTAssertEqual(result.skipped, 1)
    }
}
