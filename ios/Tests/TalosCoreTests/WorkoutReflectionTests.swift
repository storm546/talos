import Foundation
import XCTest
@testable import TalosCore

final class WorkoutReflectionTests: XCTestCase, @unchecked Sendable {
    func testWorkMatchUsesOrderedExercisesSetNumbersAndNormalizedWeight() throws {
        var old = draft(at: 100)
        old.beforeFeeling = .lowEnergy
        let earlier = try XCTUnwrap(old.reflectionWorkout(completedOnly: true))
        let recorded = WorkoutReflection(workout: earlier, after: .easy)

        var next = draft(at: 200)
        next.exercises[0].sets[0].load = "20,50"
        next.exercises[0].sets[0].effort = "7"
        let normalized = try XCTUnwrap(next.reflectionWorkout(completedOnly: true))
        XCTAssertEqual(WorkoutReflection.previous(for: normalized, in: [recorded]), recorded)
        XCTAssertEqual(earlier.before, .lowEnergy)
        XCTAssertNil(next.reflectionWorkout(completedOnly: false), "Unfilled sets do not match a prescribed workout")
        XCTAssertNil(WorkoutReflection.previous(for: earlier, in: [recorded]), "A workout cannot match itself")

        next.exercises.reverse()
        let reordered = try XCTUnwrap(next.reflectionWorkout(completedOnly: true))
        XCTAssertNil(WorkoutReflection.previous(for: reordered, in: [recorded]))
        next.exercises.reverse()
        next.exercises[0].sets.swapAt(0, 1)
        let shifted = try XCTUnwrap(next.reflectionWorkout(completedOnly: true))
        XCTAssertNil(WorkoutReflection.previous(for: shifted, in: [recorded]))
    }

    func testBeforeFeelingSurvivesDraftAndPendingEncodingButIsAbsentFromClubPayloads() throws {
        var old = draft(at: 100)
        old.beforeFeeling = .energized
        let draftData = try JSONEncoder().encode(old)
        XCTAssertEqual(try JSONDecoder().decode(StrengthWorkoutDraft.self, from: draftData).beforeFeeling, .energized)

        let finish = old.startedAt.addingTimeInterval(90)
        let submission = try StrengthWorkoutSubmission(draft: old, now: finish)
        let pendingData = try JSONEncoder().encode(submission)
        let restored = try JSONDecoder().decode(StrengthWorkoutSubmission.self, from: pendingData)
        XCTAssertEqual(restored.reflectionWorkout?.before, .energized)
        let workout = try XCTUnwrap(JSONSerialization.jsonObject(with: restored.body) as? [String: Any])
        XCTAssertEqual(Set(workout.keys), ["started_at", "ended_at", "title", "notes", "client_id"])
        let first = try XCTUnwrap(restored.sets.first)
        let set = try XCTUnwrap(JSONSerialization.jsonObject(with: first.body) as? [String: Any])
        XCTAssertEqual(Set(set.keys), ["day", "exercise_id", "set_no", "reps", "load_kg", "workout_client_id", "client_id"])

        var previousFormat = try XCTUnwrap(JSONSerialization.jsonObject(with: pendingData) as? [String: Any])
        previousFormat.removeValue(forKey: "reflectionWorkout")
        let legacy = try JSONDecoder().decode(StrengthWorkoutSubmission.self,
                                              from: JSONSerialization.data(withJSONObject: previousFormat))
        XCTAssertNil(legacy.reflectionWorkout)
        XCTAssertEqual(legacy.body, restored.body)
    }

    @MainActor
    func testHistoryEditsDeleteAndClearAreOwnedByOneAthleteAndServer() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let owner = try session(id: 1)
        let otherAthlete = try session(id: 2)
        let otherServer = try session(id: 1, server: "https://another.example")
        let coach = try session(id: 8, role: "coach")
        let file = directory.appendingPathComponent("history.json")
        let store = WorkoutReflectionJournal { _ in file }
        var latest: WorkoutReflection.Workout?
        for day in 1...31 {
            let workout = try XCTUnwrap(draft(at: Double(day) * 86_400).reflectionWorkout(completedOnly: true))
            try store.save(.easy, for: workout, session: owner)
            latest = workout
        }
        let workout = try XCTUnwrap(latest)
        let reopened = WorkoutReflectionJournal { _ in file }
        let history = try reopened.entries(for: owner)
        XCTAssertEqual(history.count, 30)
        XCTAssertEqual(history.first?.id, workout.id)
        XCTAssertEqual(history.last?.workout.startedAt, Date(timeIntervalSince1970: 2 * 86_400))
        XCTAssertThrowsError(try reopened.entries(for: otherAthlete))
        XCTAssertThrowsError(try reopened.clear(session: otherServer))
        XCTAssertThrowsError(try reopened.entries(for: coach))

        try reopened.edit(workout.id, feeling: .tooHard, session: owner)
        XCTAssertEqual(try reopened.entries(for: owner).first?.after, .tooHard)
        try reopened.remove(workout.id, session: owner)
        XCTAssertThrowsError(try reopened.edit(workout.id, feeling: .manageable, session: owner))
        XCTAssertEqual(try reopened.entries(for: owner).count, 29)
        try reopened.clear(session: owner)
        XCTAssertTrue(try reopened.entries(for: owner).isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
    }

    private func draft(at epochSeconds: TimeInterval) -> StrengthWorkoutDraft {
        var workout = StrengthWorkoutDraft(title: "Lift", now: Date(timeIntervalSince1970: epochSeconds), timeZone: .gmt)
        for id in [1, 2] {
            let exercise = TrainingExerciseName(id: id, name: "Exercise \(id)", nameEn: nil, kind: "strength")
            var block = StrengthWorkoutDraft.Exercise(exercise: exercise)
            block.sets[0].reps = "5"
            block.sets[0].load = "20.5"
            block.sets[0].completed = true
            workout.exercises.append(block)
        }
        return workout
    }

    private func session(id: Int, server: String = "https://club.example", role: String = "athlete") throws -> ClubSession {
        let data = Data(#"{"server":"\#(server)","token":"local","user":{"id":\#(id),"name":"User","role":"\#(role)","clubId":1}}"#.utf8)
        return try JSONDecoder().decode(ClubSession.self, from: data)
    }
}
