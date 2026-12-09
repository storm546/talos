import Foundation
import XCTest
@testable import TalosCore

final class NutritionPlanTests: XCTestCase {
    func testMaintainOmitsWeightAndDateAndOnlySendsUserChoices() throws {
        let write = try XCTUnwrap(NutritionPlan.GoalWrite(phase: .maintain, targetKg: nil, endDate: nil, protein: 130, fat: 65))
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: write.payload()) as? [String: Any])
        XCTAssertEqual(Set(body.keys), ["phase", "protein_g", "fat_g"])
        XCTAssertEqual(body["phase"] as? String, "maintain")
        XCTAssertEqual(body["protein_g"] as? Double, 130)
        XCTAssertNil(NutritionPlan.GoalWrite(phase: .maintain, targetKg: 80, endDate: nil, protein: 130, fat: 65))
        XCTAssertNil(NutritionPlan.GoalWrite(phase: .maintain, targetKg: nil, endDate: nil, protein: .nan, fat: 65))
    }

    func testWeightGoalUsesServerUTCWeekBoundary() throws {
        let now = try Date.ISO8601FormatStyle().parse("2026-03-29T22:30:00Z")
        XCTAssertEqual(NutritionPlan.GoalWrite.firstGoalDay(now: now), "2026-04-05")
        XCTAssertNil(NutritionPlan.GoalWrite(phase: .lose, targetKg: 75, endDate: "2026-04-04", protein: 130, fat: 65, now: now))
        XCTAssertNil(NutritionPlan.GoalWrite(phase: .gain, targetKg: 420, endDate: "2026-04-05", protein: 130, fat: 65, now: now))
        let write = try XCTUnwrap(NutritionPlan.GoalWrite(phase: .gain, targetKg: 78.5, endDate: "2026-04-05",
                                                        protein: 130, fat: 65, now: now))
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: write.payload()) as? [String: Any])
        XCTAssertEqual(body["target_weight_kg"] as? Double, 78.5)
        XCTAssertEqual(body["end_date"] as? String, "2026-04-05")
    }

    func testDecodesPublishedTargetProgramAndGoalAndChecksAccountScope() throws {
        let goal = try decode(NutritionPlan.Progress.self, #"{"athlete_id":5,"goal":{"phase":"lose","target_weight_kg":72,"end_date":"2026-12-30","rate_kg_week":0.5,"applied":false},"current_trend_kg":73}"#)
        let program = try decode(NutritionPlan.Coaching.self, #"{"athlete_id":5,"program":{"goal":"lose","rate_kg_week":0.5,"mode":"holding","expires_on":"2026-12-16","expenditure_kcal":2350,"recommended_target":{"calories":2000,"protein_g":130,"carbs_g":235,"fat_g":60}},"applied":false,"guardrail":"coach needed"}"#)
        let active = try decode(NutritionPlan.ActiveTarget.self, #"{"athlete_id":5,"under_18":true,"target":{"kcal":2250,"protein_g":null,"carbs_g":250,"fat_g":60}}"#)
        let plan = try NutritionPlan(progress: goal, coaching: program, active: active, athleteID: 5)
        XCTAssertTrue(plan.under18)
        XCTAssertEqual(plan.activeTarget?.kcal, 2250)
        XCTAssertNil(plan.activeTarget?.proteinG)
        XCTAssertEqual(plan.coaching.program?.recommendation.kcal, 2000)
        XCTAssertEqual(plan.coaching.applied, false)
        XCTAssertThrowsError(try NutritionPlan(progress: goal, coaching: program, active: active, athleteID: 6))
        let date = try Date.ISO8601FormatStyle().parse("2026-12-09T12:00:00Z")
        let write = try XCTUnwrap(NutritionPlan.GoalWrite(phase: .lose, targetKg: 72, endDate: "2026-12-30",
                                                        protein: 130, fat: 60, now: date))
        XCTAssertTrue(write.agrees(with: goal, athleteID: 5))
        XCTAssertFalse(write.agrees(with: goal, athleteID: 6))
    }

    private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(type, from: Data(json.utf8))
    }
}
