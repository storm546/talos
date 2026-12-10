import Foundation
@testable import TalosCore
import XCTest

final class TrainingWorkoutsTests: XCTestCase {
    private let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return decoder
    }()

    func testListDecodesAWorkoutWithUnrecordedDuration() throws {
        let payload = Data("""
        [{"id":42,"athlete_id":5,"title":"Workout","started_at":"2026-12-09T15:00:00+00:00",
          "ended_at":null,"duration_s":null,"notes":"","sets":0,"exercises":0,"volume_kg":0.0,
          "client_id":null,"template_id":null}]
        """.utf8)
        let workout = try XCTUnwrap(decoder.decode([TrainingWorkout].self, from: payload).first)
        XCTAssertEqual(workout.athleteId, 5)
        XCTAssertEqual(workout.sets, 0)
        XCTAssertNil(workout.durationS)
        XCTAssertNil(workout.endedAt)
    }

    func testFlatDetailGroupsSetsAndPreservesNullAndZeroLoad() throws {
        let payload = Data("""
        {"id":42,"athlete_id":5,"title":"Workout","started_at":"2026-12-09T15:00:00+00:00",
         "ended_at":"2026-12-09T16:00:00+00:00","duration_s":3600,"notes":"Tempo work",
         "sets":3,"exercises":2,"volume_kg":480.0,"client_id":null,"template_id":null,"set_logs":[
           {"id":15,"athlete_id":5,"workout_id":42,"exercise_id":21,"exercise":"Squat","set_no":1,
            "reps":8,"load_kg":60,"rpe":7.5,"day":"2026-12-09","created_at":"2026-12-09T15:30:00+00:00"},
           {"id":16,"athlete_id":5,"workout_id":42,"exercise_id":18,"exercise":"Push-up","set_no":1,
            "reps":5,"load_kg":null,"rpe":null,"day":"2026-12-09","created_at":"2026-12-09T15:35:00+00:00"},
           {"id":17,"athlete_id":5,"workout_id":42,"exercise_id":21,"exercise":"Squat","set_no":2,
            "reps":6,"load_kg":0,"rpe":null,"day":"2026-12-09","created_at":"2026-12-09T15:38:00+00:00"}]}
        """.utf8)

        let detail = try decoder.decode(TrainingWorkoutDetail.self, from: payload)
        XCTAssertTrue(detail.belongs(to: 5, workoutId: 42))
        XCTAssertFalse(detail.belongs(to: 6, workoutId: 42))
        XCTAssertFalse(detail.belongs(to: 5, workoutId: 41))
        let mixed = Data(String(decoding: payload, as: UTF8.self)
            .replacingOccurrences(of: "\"id\":16,\"athlete_id\":5", with: "\"id\":16,\"athlete_id\":6").utf8)
        XCTAssertFalse(try decoder.decode(TrainingWorkoutDetail.self, from: mixed).belongs(to: 5, workoutId: 42))
        XCTAssertEqual(detail.workout.durationS, 3600)
        XCTAssertEqual(detail.groups.map(\.id), [21, 18])
        XCTAssertEqual(detail.groups[0].sets.map(\.setNo), [1, 2])
        XCTAssertEqual(detail.groups[0].sets[0].rpe, 7.5)
        XCTAssertEqual(detail.groups[0].sets[1].loadKg, 0)
        XCTAssertNil(detail.groups[1].sets[0].loadKg)
    }

    func testCatalogueTranslationFallsBackToOriginalName() throws {
        let payload = Data("""
        [{"id":21,"name":"Клякане със щанга","name_en":"Back squat"},
         {"id":22,"name":"Лично упражнение","name_en":null}]
        """.utf8)
        let names = try decoder.decode([TrainingExerciseName].self, from: payload)
        XCTAssertEqual(names[0].title(language: "bg"), "Клякане със щанга")
        XCTAssertEqual(names[0].title(language: "en"), "Back squat")
        XCTAssertEqual(names[1].title(language: "en"), "Лично упражнение")
    }
}
