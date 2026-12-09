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

    func testExerciseOwnershipSurvivesCatalogueCachingAndLegacyRowsStayUnknown() throws {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let shared = Data(#"{"id":85,"name":"Клек","name_en":"Back squat","kind":"strength","owner_id":null}"#.utf8)
        let personal = Data(#"{"id":86,"name":"Клек","name_en":"Back squat","kind":"strength","owner_id":7}"#.utf8)
        let legacy = Data(#"{"id":85,"name":"Клек","nameEn":"Back squat","kind":"strength"}"#.utf8)
        let stock = try decoder.decode(TrainingExerciseName.self, from: shared)
        let custom = try decoder.decode(TrainingExerciseName.self, from: personal)
        XCTAssertEqual(stock.isSharedCatalogueExercise, true)
        XCTAssertEqual(custom.isSharedCatalogueExercise, false)
        XCTAssertNil(try JSONDecoder().decode(TrainingExerciseName.self, from: legacy).isSharedCatalogueExercise)
        for item in [stock, custom] {
            let restored = try JSONDecoder().decode(TrainingExerciseName.self, from: JSONEncoder().encode(item))
            XCTAssertEqual(restored, item)
        }
    }

    @MainActor
    func testReviewedCameraCountPersistsOnlyOnOriginalUnfinishedSet() async throws {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: path) }
        let owner = try session(id: 7)
        let journal = StrengthWorkoutJournal { _ in path }
        let initial = try journal.begin(title: "A", for: owner)
        var draft = initial
        draft.exercises = [exercise(), exercise()]
        try journal.update(draft, replacing: initial, for: owner)
        let first = draft.exercises[0]
        let target = try XCTUnwrap(StrengthWorkoutRepTarget(session: owner, draft: draft,
                                                            exerciseID: first.id, setID: first.sets[1].id))
        XCTAssertNil(StrengthWorkoutRepTarget(session: owner, draft: draft, exerciseID: first.id, setID: first.sets[0].id))
        XCTAssertThrowsError(try journal.applyReviewedRepetitions(101, to: target, for: owner))
        XCTAssertThrowsError(try journal.applyReviewedRepetitions(7, to: target, for: session(id: 8))) {
            XCTAssertEqual($0 as? StrengthWorkoutJournal.JournalError, .wrongAccount)
        }
        XCTAssertThrowsError(try journal.applyReviewedRepetitions(7, to: target, for: session(id: 7, server: "https://other.example"))) {
            XCTAssertEqual($0 as? StrengthWorkoutJournal.JournalError, .wrongAccount)
        }

        var concurrent = draft
        concurrent.notes = "Keep unrelated edits"
        concurrent.exercises[0].sets[1].load = "30"
        concurrent.exercises[0].sets[1].effort = "7"
        try journal.update(concurrent, replacing: draft, for: owner)
        let updated = try journal.applyReviewedRepetitions(7, to: target, for: owner)
        var expected = concurrent
        expected.exercises[0].sets[1].reps = "7"
        XCTAssertEqual(updated, expected)
        XCTAssertFalse(updated.exercises[0].sets[1].completed)
        let reopened = StrengthWorkoutJournal { _ in path }
        XCTAssertEqual(try reopened.shelf(for: owner).draft, expected)
        XCTAssertThrowsError(try reopened.applyReviewedRepetitions(8, to: target, for: owner)) {
            XCTAssertEqual($0 as? StrengthWorkoutJournal.JournalError, .draftChanged)
        }

        let next = try XCTUnwrap(StrengthWorkoutRepTarget(session: owner, draft: updated,
                                                          exerciseID: first.id, setID: first.sets[1].id))
        var completed = updated
        completed.exercises[0].sets[1].completed = true
        try reopened.update(completed, replacing: updated, for: owner)
        XCTAssertThrowsError(try reopened.applyReviewedRepetitions(8, to: next, for: owner))
        try reopened.discardDraft(completed.id, for: owner)
        _ = try reopened.begin(title: "A different workout", for: owner)
        XCTAssertThrowsError(try reopened.applyReviewedRepetitions(8, to: next, for: owner))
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

    @MainActor
    func testPlanStartPreservesOpenDraftAndPersistsPrescription() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let journal = StrengthWorkoutJournal { _ in directory.appendingPathComponent("workout.json") }
        let athlete = try session(id: 1)
        let today = try XCTUnwrap(AthleteWeightHistory.date("2026-12-09"))
        XCTAssertFalse(journal.hasDraft(for: athlete))
        let original = try journal.begin(title: "In progress", for: athlete)
        XCTAssertTrue(journal.hasDraft(for: athlete))
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let plan = try decoder.decode(EffectiveDayPlan.self, from: Data("""
        {
          "day": "2026-12-09", "mode": "lighter",
          "plans": [{"id": 4, "title": "Squat day", "notes": "", "items": [
            {"id": 5, "exercise_id": 85, "exercise": "Squat", "weekday": 2, "sets": 2, "reps": 5}
          ]}],
          "recent_sets": [
            {"id": 9, "day": "2026-12-08", "exercise_id": 85, "workout_id": 3,
             "set_no": 1, "reps": 6, "load_kg": 20}
          ]
        }
        """.utf8)).validated(day: "2026-12-09")

        XCTAssertEqual(try journal.begin(plan: plan, planID: 4, for: athlete, now: today, timeZone: .gmt), original)
        try journal.discardDraft(original.id, for: athlete)
        XCTAssertFalse(journal.hasDraft(for: athlete))
        var draft = try journal.begin(plan: plan, planID: 4, for: athlete, now: today, timeZone: .gmt)
        let reopened = StrengthWorkoutJournal { _ in directory.appendingPathComponent("workout.json") }
        XCTAssertTrue(reopened.hasDraft(for: athlete))
        XCTAssertEqual(try journal.shelf(for: athlete).draft, draft)
        XCTAssertEqual(draft.planId, 4)
        XCTAssertEqual(draft.title, "Squat day")
        XCTAssertEqual(draft.exercises[0].sets.map(\.reps), ["5", "5"])
        XCTAssertEqual(draft.exercises[0].sets[0].previousReps, 6)
        XCTAssertEqual(draft.exercises[0].sets[0].previousLoadKg, 20)
        XCTAssertEqual(draft.exercises[0].sets[0].load, "")
        draft.exercises[0].sets[0].completed = true
        let submission = try StrengthWorkoutSubmission(draft: draft, now: today.addingTimeInterval(60))
        XCTAssertEqual(try object(submission.sets[0].body)["plan_id"] as? Int, 4)
    }

    @MainActor
    func testTemplateStartsAndSavesTheSupersetPrescription() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let journal = StrengthWorkoutJournal { _ in directory.appendingPathComponent("workout.json") }
        let athlete = try session(id: 1)
        let today = try XCTUnwrap(AthleteWeightHistory.date("2026-12-09"))
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let template = try decoder.decode(WorkoutTemplate.self, from: Data("""
        {"id":22,"owner_id":2,"club_id":1,"title":"Superset plan","items":[
          {"exercise_id":85,"exercise":"Squat","sets":2,"reps":5,"load_kg":40,"rest_s":70,"superset":1},
          {"exercise_id":86,"exercise":"Row","sets":2,"reps":8,"rest_s":45,"superset":1}
        ]}
        """.utf8))
        let recent = try decoder.decode([EffectiveDayPlan.PreviousSet].self, from: Data("""
        [{"id":9,"day":"2026-12-08","exercise_id":86,"workout_id":3,"set_no":1,"reps":7,"load_kg":20}]
        """.utf8))

        let open = try journal.begin(title: "In progress", for: athlete)
        XCTAssertEqual(try journal.begin(template: template, recent: recent, for: athlete), open)
        try journal.discardDraft(open.id, for: athlete)
        var draft = try journal.begin(template: template, recent: recent, for: athlete, now: today, timeZone: .gmt)
        XCTAssertEqual(try journal.shelf(for: athlete).draft, draft)
        XCTAssertEqual(draft.templateId, 22)
        XCTAssertEqual(draft.exercises.map(\.restSeconds), [70, 45])
        XCTAssertEqual(draft.exercises[1].sets.map(\.load), ["20.0", "20.0"])
        XCTAssertEqual(draft.exercises[1].sets[0].previousReps, 7)
        draft.exercises[0].sets[0].completed = true
        XCTAssertFalse(draft.restsAfter(exerciseID: draft.exercises[0].id, setID: draft.exercises[0].sets[0].id))
        draft.exercises[1].sets[0].completed = true
        XCTAssertTrue(draft.restsAfter(exerciseID: draft.exercises[1].id, setID: draft.exercises[1].sets[0].id))

        let submission = try StrengthWorkoutSubmission(draft: draft, now: today.addingTimeInterval(60))
        XCTAssertEqual(try object(submission.body)["template_id"] as? Int, 22)
        let copy = try XCTUnwrap(submission.templatePrescription)
        XCTAssertEqual(copy.items.map(\.sets), [1, 1])
        XCTAssertEqual(copy.items.map(\.reps), [5, 8])
        XCTAssertEqual(copy.items.map(\.superset), [1, 1])
        XCTAssertEqual(copy.items.map(\.loadKg), [40, 20])
        XCTAssertEqual(copy.items.map(\.restS), [70, 45])
        XCTAssertTrue(copy.items.allSatisfy { $0.exercise == nil })
    }

    func testExerciseOrderAndSupersetLinksKeepIdentitiesAndValues() throws {
        var draft = StrengthWorkoutDraft(title: "Training")
        draft.exercises = (0..<4).map { index in
            var item = StrengthWorkoutDraft.Exercise(exercise: TrainingExerciseName(
                id: 80 + index, name: "E\(index)", nameEn: "E\(index)", kind: "strength"))
            item.sets[0].reps = String(index + 1)
            return item
        }
        let original = draft.exercises
        let ids = original.map(\.id)
        XCTAssertTrue(draft.toggleSupersetWithNext(ids[0]))
        XCTAssertTrue(draft.toggleSupersetWithNext(ids[1]))
        XCTAssertEqual(draft.exercises.map(\.superset), [1, 1, 1, nil])
        XCTAssertTrue(draft.isLinkedToNext(exerciseID: ids[1]))
        XCTAssertFalse(draft.isLinkedToNext(exerciseID: ids[2]))

        // Unlinking the middle pair leaves a lone member, which is not a superset.
        XCTAssertTrue(draft.toggleSupersetWithNext(ids[1]))
        XCTAssertEqual(draft.exercises.map(\.superset), [1, 1, nil, nil])
        XCTAssertTrue(draft.toggleSupersetWithNext(ids[0]))
        XCTAssertEqual(draft.exercises.map(\.superset), [nil, nil, nil, nil])
        XCTAssertFalse(draft.moveExercise(ids[0], by: -1))
        XCTAssertTrue(draft.moveExercise(ids[0], by: 2))
        XCTAssertEqual(draft.exercises.map(\.id), [ids[1], ids[2], ids[0], ids[3]])
        XCTAssertEqual(Set(draft.exercises.map(\.id)), Set(ids))
        for item in original {
            let moved = try XCTUnwrap(draft.exercises.first { $0.id == item.id })
            XCTAssertEqual(moved.sets, item.sets)
        }
    }

    func testRepeatedGroupIDsSplitWhenMovedAndRemovalRepairsGroups() {
        var draft = StrengthWorkoutDraft(title: "Training")
        draft.exercises = (0..<5).map { index in
            var item = StrengthWorkoutDraft.Exercise(exercise: TrainingExerciseName(
                id: 90 + index, name: "E\(index)", nameEn: nil, kind: nil))
            item.superset = [1, 1, nil, 1, 1][index]
            return item
        }
        let ids = draft.exercises.map(\.id)
        // Legacy drafts may reuse an id for separate runs; touching the order gives each run its own group.
        draft.moveExercise(ids[0], by: 1)
        XCTAssertEqual(draft.exercises.map(\.superset), [1, 1, nil, 2, 2])
        draft.removeExercise(draft.exercises[0].id)
        XCTAssertEqual(draft.exercises.map(\.superset), [nil, nil, 2, 2])
        // Linking an exercise to a neighbouring group absorbs the whole group.
        XCTAssertTrue(draft.toggleSupersetWithNext(draft.exercises[1].id))
        XCTAssertEqual(draft.exercises.map(\.superset), [nil, 3, 3, 3])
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

    private func session(id: Int, server: String = "https://club.example") throws -> ClubSession {
        let data = Data(#"{"server":"\#(server)","token":"session-token","user":{"id":\#(id),"name":"Athlete","role":"athlete","clubId":1}}"#.utf8)
        return try JSONDecoder().decode(ClubSession.self, from: data)
    }
}
