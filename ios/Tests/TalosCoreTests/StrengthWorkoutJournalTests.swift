import Foundation
import XCTest
@testable import TalosCore

final class StrengthWorkoutJournalTests: XCTestCase {
    func testFinishFreezesWorkoutAndValidCompletedSetPayloads() throws {
        let start = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-12-09T23:15:00Z"))
        let zone = try XCTUnwrap(TimeZone(identifier: "Europe/Sofia"))
        var draft = StrengthWorkoutDraft(title: " Training ", now: start, timeZone: zone)
        draft.notes = "Keep the original notes"
        draft.exercises = [exercise()]
        let finish = start.addingTimeInterval(92)
        let submission = try StrengthWorkoutSubmission(draft: draft, now: finish)
        let workout = try object(submission.body)
        XCTAssertEqual(workout["client_id"] as? String, draft.id.uuidString.lowercased())
        XCTAssertEqual(workout["started_at"] as? String, "2026-12-09T23:15:00Z")
        XCTAssertEqual(workout["ended_at"] as? String, "2026-12-09T23:16:32Z")
        XCTAssertEqual(workout["title"] as? String, "Training")
        XCTAssertEqual(submission.duration, 92)
        XCTAssertEqual(submission.volumeKg, 82)
        XCTAssertEqual(submission.sets.map(\.ordinal), [1, 3])
        let first = try object(submission.sets[0].body)
        let third = try object(submission.sets[1].body)
        XCTAssertEqual(first["day"] as? String, "2026-12-10")
        XCTAssertEqual(first["exercise_id"] as? Int, 85)
        XCTAssertEqual(first["workout_client_id"] as? String, draft.id.uuidString.lowercased())
        XCTAssertEqual(first["load_kg"] as? Double, 20.5)
        XCTAssertEqual(first["rpe"] as? Double, 6.5)
        XCTAssertEqual(third["reps"] as? Int, 8)
        XCTAssertNil(third["load_kg"])

        let restored = try JSONDecoder().decode(StrengthWorkoutSubmission.self, from: JSONEncoder().encode(submission))
        XCTAssertEqual(restored, submission)
        XCTAssertEqual(restored.body, submission.body)
        XCTAssertEqual(restored.sets.map(\.body), submission.sets.map(\.body))
    }

    func testOverDayDurationRequiresReviewAndLateDraftCannotUpload() throws {
        let start = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-12-01T10:00:00Z"))
        var draft = StrengthWorkoutDraft(title: "Training", now: start, timeZone: .gmt)
        draft.exercises = [exercise()]
        let late = start.addingTimeInterval(86_401)
        XCTAssertThrowsError(try StrengthWorkoutSubmission(draft: draft, now: late)) {
            XCTAssertEqual($0 as? StrengthWorkoutSubmission.PrepareError, .durationTooLong)
        }
        let noDuration = try StrengthWorkoutSubmission(draft: draft, now: late, acceptWithoutDuration: true)
        XCTAssertNil(try object(noDuration.body)["ended_at"])
        XCTAssertNil(noDuration.duration)
        XCTAssertThrowsError(try StrengthWorkoutSubmission(draft: draft, now: start.addingTimeInterval(32 * 86_400),
                                                              acceptWithoutDuration: true)) {
            XCTAssertEqual($0 as? StrengthWorkoutSubmission.PrepareError, .dayExpired)
        }
    }

    @MainActor
    func testDraftReloadAndPartialSyncRetryPreservePayloadAndScope() async throws {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: path) }
        let owner = try session(id: 7)
        let firstJournal = StrengthWorkoutJournal { _ in path }
        let original = try firstJournal.begin(title: "A", for: owner)
        var draft = original
        draft.exercises = [exercise()]
        try firstJournal.update(draft, replacing: original, for: owner)

        let reopened = StrengthWorkoutJournal { _ in path }
        XCTAssertEqual(try reopened.shelf(for: owner).draft, draft)
        XCTAssertThrowsError(try reopened.shelf(for: session(id: 8))) {
            XCTAssertEqual($0 as? StrengthWorkoutJournal.JournalError, .wrongAccount)
        }
        XCTAssertThrowsError(try reopened.update(original, replacing: original, for: owner)) {
            XCTAssertEqual($0 as? StrengthWorkoutJournal.JournalError, .draftChanged)
        }
        let item = try reopened.finish(draft.id, for: owner, now: draft.startedAt.addingTimeInterval(90))
        XCTAssertNil(try reopened.shelf(for: owner).draft)

        var tried: [Data] = []
        do {
            _ = try await reopened.sync(item.id, for: owner, verify: { _, _ in XCTFail("No parent acknowledgement yet") },
                                         uploadWorkout: { pending in
                XCTAssertEqual(pending.body, item.body)
                return 22
            }, uploadSet: { set, workoutID in
                XCTAssertEqual(workoutID, 22)
                tried.append(set.body)
                if tried.count == 2 { throw URLError(.networkConnectionLost) }
            })
            XCTFail("Expected partial sync")
        } catch {
            XCTAssertEqual((error as? URLError)?.code, .networkConnectionLost)
        }

        let resumed = StrengthWorkoutJournal { _ in path }
        let pending = try XCTUnwrap(try resumed.shelf(for: owner).pending.first)
        XCTAssertEqual(pending.receiptID, 22)
        XCTAssertEqual(pending.syncedSets, 1)
        let result = try await resumed.sync(item.id, for: owner, verify: { candidate, workoutID in
            XCTAssertEqual(workoutID, 22)
            XCTAssertEqual(candidate.body, item.body)
        }, uploadWorkout: { _ in
            XCTFail("Replacing an acknowledged workout could resurrect erased data")
            return 0
        }, uploadSet: { set, _ in
            tried.append(set.body)
        })
        XCTAssertEqual(result, .saved)
        XCTAssertEqual(tried, [item.sets[0].body, item.sets[1].body, item.sets[1].body])
        XCTAssertTrue(try resumed.shelf(for: owner).pending.isEmpty)
    }

    private func exercise() -> StrengthWorkoutDraft.Exercise {
        var exercise = StrengthWorkoutDraft.Exercise(exercise: TrainingExerciseName(
            id: 85, name: "Клек", nameEn: "Squat", kind: "strength"
        ))
        exercise.sets[0].reps = "4"
        exercise.sets[0].load = "20,5"
        exercise.sets[0].effort = "6.5"
        exercise.sets[0].completed = true
        exercise.sets[2].reps = "8"
        exercise.sets[2].completed = true
        return exercise
    }

    private func object(_ data: Data) throws -> [String: Any] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    private func session(id: Int) throws -> ClubSession {
        let data = Data(#"{"server":"https://club.example","token":"session-token","user":{"id":\#(id),"name":"Athlete","role":"athlete","clubId":1}}"#.utf8)
        return try JSONDecoder().decode(ClubSession.self, from: data)
    }
}
