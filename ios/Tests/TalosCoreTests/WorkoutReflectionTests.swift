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

    func testLighterSuggestionNeedsRecentTooHardMatchAndRespectsChoices() throws {
        func entry(_ day: Int, _ feeling: WorkoutReflection.After) throws -> WorkoutReflection {
            WorkoutReflection(workout: try XCTUnwrap(draft(at: Double(day) * 86_400).reflectionWorkout(completedOnly: true)),
                              after: feeling)
        }
        let hard = try entry(10, .tooHard)
        let target = "1970-01-20"
        func ask(_ history: [WorkoutReflection], day: String = target, dismissed: Set<UUID> = [],
                 adjusted: Bool = false, drafting: Bool = false) -> AdaptiveWorkout.Suggestion? {
            AdaptiveWorkout.suggestion(planExerciseIDs: [1, 2], day: day, history: history, dismissed: dismissed,
                                       hasAdjustment: adjusted, hasActiveDraft: drafting)
        }
        XCTAssertEqual(ask([hard])?.evidenceDay, hard.workout.day)
        XCTAssertNil(ask([hard], day: "1970-02-09"), "29 days old is outside the window")
        XCTAssertNotNil(ask([hard], day: "1970-02-08"), "28 days old is inside the window")
        XCTAssertNil(ask([hard], day: hard.workout.day), "Same day is not prior")
        XCTAssertNil(ask([hard, try entry(15, .manageable)]), "A newer calmer response supersedes")
        XCTAssertNil(ask([hard, try entry(15, .easy)]))
        XCTAssertNotNil(ask([try entry(15, .manageable), try entry(16, .tooHard)]))
        XCTAssertNil(ask([hard], dismissed: [hard.id]))
        XCTAssertNil(ask([hard], adjusted: true), "An explicit adjustment is never overwritten")
        XCTAssertNil(ask([hard], drafting: true), "An active draft is never overwritten")
        XCTAssertNil(AdaptiveWorkout.suggestion(planExerciseIDs: [2, 1], day: target, history: [hard], dismissed: [],
                                                hasAdjustment: false, hasActiveDraft: false))

        var legacy = try JSONSerialization.jsonObject(with: JSONEncoder().encode(hard)) as? [String: Any] ?? [:]
        var workout = legacy["workout"] as? [String: Any] ?? [:]
        workout.removeValue(forKey: "exerciseIDs")
        legacy["workout"] = workout
        let old = try JSONDecoder().decode(WorkoutReflection.self, from: JSONSerialization.data(withJSONObject: legacy))
        XCTAssertNil(old.workout.exerciseIDs)
        XCTAssertNil(ask([old]), "History without exercise IDs stays unknown")
    }

    @MainActor
    func testAcceptedLighterDayLinksSameDayOutcomeAndFollowsForget() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let owner = try session(id: 1)
        let file = directory.appendingPathComponent("history.json")
        let store = WorkoutReflectionJournal { _ in file }
        let hard = try XCTUnwrap(draft(at: 86_400).reflectionWorkout(completedOnly: true))
        try store.save(.tooHard, for: hard, session: owner)
        XCTAssertEqual(AdaptiveLearning.preferenceKey(owner: owner.owner), "adaptive.workouts." + owner.owner)
        XCTAssertThrowsError(try store.accept(UUID(), day: "1970-01-06", exerciseIDs: [1, 2], session: owner))
        try store.accept(hard.id, day: "1970-01-06", exerciseIDs: [1, 2], session: owner)
        try store.accept(hard.id, day: "1970-01-06", exerciseIDs: [1, 2], session: owner)
        let reopened = WorkoutReflectionJournal { _ in file }
        XCTAssertEqual(try reopened.accepted(session: owner).count, 1, "One record per day and routine")
        XCTAssertEqual(try reopened.dismissed(session: owner), [hard.id], "Undo never re-prompts the same evidence")
        XCTAssertThrowsError(try reopened.accepted(session: session(id: 2)))

        func outcome(_ day: String = "1970-01-12") throws -> WorkoutReflection.After? {
            AdaptiveWorkout.lastOutcome(planExerciseIDs: [1, 2], day: day, accepted: try reopened.accepted(session: owner),
                                        history: try reopened.entries(for: owner))?.after
        }
        XCTAssertNil(try outcome(), "No rating saved yet")
        let lighter = try XCTUnwrap(draft(at: 5 * 86_400).reflectionWorkout(completedOnly: true))
        try reopened.save(.manageable, for: lighter, session: owner)
        XCTAssertNil(try outcome(), "Same-day unrelated workout is not evidence")
        try reopened.linkStartedWorkout(lighter.id, day: "1970-01-06", exerciseIDs: [1, 2], session: owner)
        XCTAssertEqual(try outcome(), .manageable)
        XCTAssertNil(try outcome("1970-01-06"), "Only visits after that day")
        try reopened.edit(lighter.id, feeling: .easy, session: owner)
        XCTAssertEqual(try outcome(), .easy, "Correction replaces the linked outcome")
        try reopened.withdraw(day: "1970-01-06", session: owner)
        XCTAssertNil(try outcome(), "Undo removes attribution")
        XCTAssertTrue(try reopened.dismissed(session: owner).contains(hard.id))
        try reopened.remove(lighter.id, session: owner)
        XCTAssertNil(try outcome())
        try reopened.remove(hard.id, session: owner)
        XCTAssertTrue(try reopened.accepted(session: owner).isEmpty)
        XCTAssertTrue(try reopened.dismissed(session: owner).isEmpty)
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
