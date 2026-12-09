import Foundation
import XCTest
@testable import TalosCore

final class HealthWorkoutImportTests: XCTestCase {
    func testPayloadPreservesLocalDayActiveTimeAndOpaqueIdentityAcrossRelaunch() throws {
        let start = try date("2026-03-28T22:30:00Z")
        let finished = start.addingTimeInterval(7_200)
        let workout = sample(start: start, active: 3_120.9, end: finished)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "Europe/Sofia"))
        var state = HealthWorkoutImport.Ledger()
        let active = try XCTUnwrap(HealthWorkoutImport.activeMinutes(workout))
        let item = try state.enqueue(workout, kind: .conditioning, minutes: active, rpe: 0,
                                     now: finished, calendar: calendar)
        let restored = try JSONDecoder().decode(HealthWorkoutImport.Ledger.self, from: JSONEncoder().encode(state))
        let retry = try XCTUnwrap(restored.pending.first)
        XCTAssertEqual(item, retry)
        XCTAssertNotEqual(item.id, workout.id)

        let body = HealthWorkoutImport.payload(for: item)
        XCTAssertEqual(body, HealthWorkoutImport.payload(for: retry))
        let payload = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        XCTAssertEqual(Set(payload.keys), ["kind", "minutes", "rpe", "source", "client_id", "day"])
        XCTAssertEqual(payload["minutes"] as? Int, 52)
        XCTAssertEqual(payload["kind"] as? String, "conditioning")
        XCTAssertEqual(payload["rpe"] as? Int, 0)
        XCTAssertEqual(payload["source"] as? String, "manual")
        XCTAssertEqual(payload["day"] as? String, "2026-03-29")
        XCTAssertEqual(payload["client_id"] as? String, item.id.uuidString.lowercased())
    }

    func testKnownStartsHonorTheFiveMinuteBoundaryAndHandledItemsStayHidden() throws {
        let start = try date("2026-12-09T14:00:00Z")
        let now = start.addingTimeInterval(15_000)
        let workout = sample(start: start, active: 1_800)
        let anotherPublisher = sample(start: start.addingTimeInterval(60), active: 1_760)
        let otherWorkout = sample(start: start.addingTimeInterval(301), active: 1_800)
        var state = HealthWorkoutImport.Ledger()
        XCTAssertTrue(state.offers([workout], knownStarts: [start.addingTimeInterval(-300)], now: now).isEmpty)
        XCTAssertEqual(state.offers([otherWorkout], knownStarts: [start], now: now).map(\.id), [otherWorkout.id])
        let pending = try state.enqueue(workout, kind: .gym, minutes: 30, rpe: 7, now: now)
        XCTAssertThrowsError(try state.enqueue(anotherPublisher, kind: .gym, minutes: 30, rpe: 7, now: now)) {
            XCTAssertEqual($0 as? HealthWorkoutImport.ImportError, .alreadyHandled)
        }
        try state.complete(pending)
        XCTAssertTrue(state.pending.isEmpty)
        XCTAssertEqual(state.offers([workout, anotherPublisher, otherWorkout], knownStarts: [], now: now).map(\.id),
                       [otherWorkout.id])
        state.dismiss(otherWorkout)
        XCTAssertTrue(state.offers([otherWorkout], knownStarts: [], now: now).isEmpty)
    }

    func testReviewWindowIncludesUTCDateBoundaryWithoutUsingHealthData() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "Europe/Sofia"))
        let now = try date("2026-12-09T23:57:00+00:00")
        XCTAssertEqual(HealthWorkoutImport.serverDays(now: now, calendar: calendar), "2026-12-08"..."2026-12-10")
        let source = try date("2026-12-09T22:00:01.123456+00:00")
        let shifted = try date("2026-12-10T00:00:01.123+02:00")
        XCTAssertEqual(source.timeIntervalSince(shifted), 0, accuracy: 0.001)
    }

    func testExpiredUnfinishedAndOutOfBoundsWorkoutsAreUnavailable() throws {
        let now = try date("2026-12-09T14:00:00Z")
        let stale = sample(start: now.addingTimeInterval(-259_200), active: 3_600)
        let unfinished = sample(start: now.addingTimeInterval(-3_600), active: 600, end: now.addingTimeInterval(1))
        let tooLong = sample(start: now.addingTimeInterval(-37_000), active: 36_060)
        var state = HealthWorkoutImport.Ledger()
        XCTAssertTrue(state.offers([stale, unfinished, tooLong], knownStarts: [], now: now).isEmpty)
        XCTAssertThrowsError(try state.enqueue(unfinished, kind: .practice, minutes: 10, rpe: 8, now: now))
        let recent = sample(start: now.addingTimeInterval(-3_600), active: 600)
        XCTAssertThrowsError(try state.enqueue(recent, kind: .practice, minutes: 10, rpe: 11, now: now))
    }

    private func sample(start: Date, active: TimeInterval, end: Date? = nil) -> HealthWorkout {
        HealthWorkout(id: UUID(), start: start, duration: active,
                      source: HealthSource(identifier: "private.health.publisher", name: "Apple Watch"),
                      activity: 37, end: end)
    }

    private func date(_ string: String) throws -> Date {
        try HealthWorkoutImport.serverStart(string)
    }
}
