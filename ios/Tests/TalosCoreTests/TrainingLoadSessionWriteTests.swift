import Foundation
import XCTest
@testable import TalosCore

final class TrainingLoadSessionWriteTests: XCTestCase, @unchecked Sendable {
    func testSessionAndConfirmedRestUseServerBoundsAndExactPayload() throws {
        let now = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-12-09T23:15:00Z"))
        let session = try TrainingLoadSessionWrite(day: "2026-12-09", kind: .conditioning, minutes: 45, rpe: 6, now: now)
        let payload = try object(session.body)
        XCTAssertEqual(Set(payload.keys), ["client_id", "day", "kind", "minutes", "rpe", "source"])
        XCTAssertEqual(payload["client_id"] as? String, session.id.uuidString.lowercased())
        XCTAssertEqual(payload["minutes"] as? Int, 45)
        XCTAssertEqual(payload["rpe"] as? Int, 6)
        XCTAssertEqual(payload["kind"] as? String, "conditioning")
        XCTAssertEqual(payload["source"] as? String, "manual")

        XCTAssertThrowsError(try TrainingLoadSessionWrite(day: "2026-12-09", kind: .other, minutes: 0, rpe: 0, now: now)) {
            XCTAssertEqual($0 as? TrainingLoadSessionWrite.ValidationError, .restNeedsConfirmation)
        }
        let rest = try TrainingLoadSessionWrite(day: "2026-12-10", kind: .gym, minutes: 0, rpe: 0,
                                               confirmedRest: true, now: now)
        XCTAssertTrue(rest.isRest)
        XCTAssertEqual(rest.kind, .other)
        XCTAssertEqual(try object(rest.body)["minutes"] as? Int, 0)
        XCTAssertTrue(TrainingLoadSessionWrite.canLog(on: "2026-11-09", now: now))
        XCTAssertFalse(TrainingLoadSessionWrite.canLog(on: "2026-11-08", now: now))
        XCTAssertFalse(TrainingLoadSessionWrite.canLog(on: "2026-12-11", now: now))
        XCTAssertFalse(TrainingLoadSessionWrite.canLog(on: "2026-11-31", now: now))
        let zone = try XCTUnwrap(TimeZone(identifier: "Europe/Sofia"))
        let selectable = TrainingLoad.selectableDates(now: now, timeZone: zone)
        XCTAssertTrue(selectable.contains(now))
        XCTAssertEqual(talosDay(selectable.upperBound, timeZone: zone), "2026-12-10")
        XCTAssertThrowsError(try TrainingLoadSessionWrite(day: session.day, kind: .practice, minutes: 601, rpe: 5, now: now))
        XCTAssertThrowsError(try TrainingLoadSessionWrite(day: session.day, kind: .practice, minutes: 100, rpe: 11, now: now))
    }

    @MainActor
    func testRetryAfterLostAcknowledgementKeepsExactBytesAccountAndEraseReceipt() async throws {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: path) }
        let session = try owner(athlete: 5)
        let today = talosDay()
        let entry = try TrainingLoadSessionWrite(day: today, kind: .gym, minutes: 55, rpe: 7)
        let queue = TrainingLoadSessionQueue { _ in path }
        let queued = try queue.enqueue(entry, for: session)
        let duplicate = try TrainingLoadSessionWrite(day: today, kind: .gym, minutes: 55, rpe: 7)
        XCTAssertEqual(try queue.enqueue(duplicate, for: session), queued)

        do {
            _ = try await queue.send(queued.id, for: session) { attempt in
                XCTAssertEqual(attempt.body, entry.body)
                throw URLError(.networkConnectionLost)
            }
            XCTFail("Expected a retry after the response was lost")
        } catch { XCTAssertEqual((error as? URLError)?.code, .networkConnectionLost) }

        let reopened = TrainingLoadSessionQueue { _ in path }
        XCTAssertEqual(try reopened.entries(for: session), [entry])
        XCTAssertThrowsError(try reopened.entries(for: owner(athlete: 6)))
        XCTAssertThrowsError(try reopened.entries(for: owner(athlete: 5, host: "https://different.example")))
        let result = try await reopened.send(entry.id, for: session) { attempt in
            XCTAssertEqual(attempt.id, queued.id)
            XCTAssertEqual(attempt.body, entry.body)
            throw ClubError.erasedClientID
        }
        XCTAssertEqual(result, .erased)
        XCTAssertTrue(try reopened.entries(for: session).isEmpty)
    }

    private func owner(athlete: Int, host: String = "https://club.example") throws -> ClubSession {
        let json = #"{"server":"\#(host)","token":"local","user":{"id":\#(athlete),"name":"Athlete","role":"athlete","clubId":1}}"#
        return try JSONDecoder().decode(ClubSession.self, from: Data(json.utf8))
    }

    private func object(_ data: Data) throws -> [String: Any] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }
}
