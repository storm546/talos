import Foundation
import XCTest
@testable import TalosCore

final class HuaweiLocalHistoryTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: directory) }

    private func store(_ name: String) -> HuaweiLocalHistory {
        HuaweiLocalHistory(file: directory.appendingPathComponent(name))
    }

    private func workouts(_ json: String) throws -> [HealthWorkout] {
        try HuaweiMotionExport.parse(Data(json.utf8), now: now).workouts
    }

    func testOlderThanTwoDaysIsKeptAndTotalsLastSevenDays() throws {
        let list = try workouts(#"[{"startTime":1799990000000,"totalTime":1800000},{"startTime":1799500000000,"totalTime":600000},{"startTime":1790000000000,"totalTime":3600000}]"#)
        let history = store("a")
        XCTAssertEqual(try history.add(list, now: now), 3)
        let entries = try history.entries()
        XCTAssertEqual(entries.count, 3)
        XCTAssertTrue(entries.contains { now.timeIntervalSince($0.start) > 2 * 86_400 })
        // 1799990000 is 10000 s ago, 1799500000 is ~5.8 days ago, 1790000000 is far outside 7 days.
        XCTAssertEqual(HuaweiLocalHistory.minutes(entries, now: now), 40)
    }

    func testReimportAndDuplicatesAddNothing() throws {
        let list = try workouts(#"[{"startTime":1799990000000,"totalTime":1800000}]"#)
        let history = store("a")
        XCTAssertEqual(try history.add(list + list, now: now), 1)
        XCTAssertEqual(try history.add(list, now: now), 0)
        XCTAssertEqual(try history.entries().count, 1)
    }

    func testRollingWeekCountsOnlyOverlappingSecondsAcrossClockChange() throws {
        let iso = ISO8601DateFormatter()
        let now = try XCTUnwrap(iso.date(from: "2026-04-04T02:00:00+03:00"))
        let start = now.addingTimeInterval(-7 * 86_400)
        func entry(_ date: Date, _ seconds: Double) -> HuaweiLocalHistory.Entry {
            .init(id: UUID(), start: date, duration: seconds)
        }
        // Sofia advances from 03:00 to 04:00 during this workout.
        let beforeJump = try XCTUnwrap(iso.date(from: "2026-03-29T02:45:00+02:00"))
        let afterJump = try XCTUnwrap(iso.date(from: "2026-03-29T04:15:00+03:00"))
        let sessions = [
            entry(start.addingTimeInterval(-60), 60), // Ends at the cutoff.
            entry(start.addingTimeInterval(-50), 90), // 40 seconds in the window.
            entry(beforeJump, afterJump.timeIntervalSince(beforeJump)), // 30 elapsed minutes.
            entry(now.addingTimeInterval(-25), 90), // 25 seconds have elapsed.
            entry(now, 60)
        ]
        XCTAssertEqual(HuaweiLocalHistory.minutes(sessions, now: now), 31)
    }

    func testOwnersAreIsolatedAndClearOnlyAffectsOne() throws {
        XCTAssertNotEqual(HuaweiLocalHistory.ownerKey(nil), HuaweiLocalHistory.ownerKey("https://x#1"))
        let guest = store("guest"), account = store("account")
        try guest.add(workouts(#"[{"startTime":1799990000000,"totalTime":1800000}]"#), now: now)
        XCTAssertEqual(try account.entries().count, 0)
        try account.add(workouts(#"[{"startTime":1799900000000,"totalTime":600000}]"#), now: now)
        try guest.clear()
        XCTAssertEqual(try guest.entries().count, 0)
        XCTAssertEqual(try account.entries().count, 1)
    }

    func testCapKeepsNewestAndStoresNoExtraFields() throws {
        let items = (0..<(HuaweiLocalHistory.cap + 5)).map {
            #"{"startTime":\#(1_700_000_000_000 + $0 * 120_000),"totalTime":60000,"detailData":"gps","remark":"note"}"#
        }
        let history = store("cap")
        try history.add(workouts("[" + items.joined(separator: ",") + "]"), now: now)
        let entries = try history.entries()
        XCTAssertEqual(entries.count, HuaweiLocalHistory.cap)
        XCTAssertEqual(entries.first?.start, Date(timeIntervalSince1970: 1_700_000_000 + Double(HuaweiLocalHistory.cap + 4) * 120))
        let text = try String(contentsOf: history.file, encoding: .utf8)
        XCTAssertFalse(text.contains("gps") || text.contains("note"))
    }
}
