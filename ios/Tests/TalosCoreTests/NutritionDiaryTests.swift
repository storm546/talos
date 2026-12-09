import Foundation
import XCTest
@testable import TalosCore

final class NutritionDiaryTests: XCTestCase {
    func testDiaryEditKeepsServingOnMealMoveAndRejectsInvalidQuickValues() throws {
        let decoder = JSONDecoder()
        let food = try decoder.decode(NutritionDiary.Entry.self, from: Data(
            #"{"id":1,"athleteId":5,"day":"2026-12-09","meal":"lunch","grams":42.5,"kcal":140}"#.utf8
        ))
        let move = try XCTUnwrap(NutritionDiary.EntryEdit(entry: food, meal: .dinner, grams: 42.5,
            label: "", kcal: nil, protein: nil, carbs: nil, fat: nil))
        let payload = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(move)) as? [String: String])
        XCTAssertEqual(payload, ["meal": "dinner"])

        let quick = try decoder.decode(NutritionDiary.Entry.self, from: Data(
            #"{"id":2,"athleteId":5,"day":"2026-12-09","meal":"snack","kcal":100,"label":"Shake"}"#.utf8
        ))
        XCTAssertNil(NutritionDiary.EntryEdit(entry: quick, meal: .snack, grams: nil,
            label: "Shake", kcal: 100, protein: -1, carbs: 0, fat: 0))
    }

    func testDiaryDecodesServerAmountsAndLocalizesNames() throws {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let summary = try decoder.decode(NutritionDiary.Summary.self, from: Data("""
            {
              "athlete_id": 7,
              "day": "2026-12-09",
              "totals": {"kcal": 220.5, "protein_g": 5.2, "carbs_g": 52.3, "fat_g": 2.4, "fibre_g": 4.2},
              "by_meal_kcal": {"breakfast": 160.5, "lunch": 0.0, "dinner": 0.0, "snack": 60.0},
              "target": null
            }
            """.utf8))
        let entries = try decoder.decode([NutritionDiary.Entry].self, from: Data("""
            [
              {"id": 31, "athlete_id": 7, "day": "2026-12-09", "meal": "snack", "food_id": null,
               "name_bg": "Тахан", "name_en": "", "grams": null, "kcal": 60.0},
              {"id": 30, "athlete_id": 7, "day": "2026-12-09", "meal": "breakfast", "food_id": 40,
               "name_bg": "Овес", "name_en": "Oats", "grams": 42.5, "kcal": 160.5}
            ]
            """.utf8))

        let diary = NutritionDiary(summary: summary, entries: entries)
        XCTAssertEqual(diary.summary.athleteId, 7)
        XCTAssertEqual(diary.summary.day, "2026-12-09")
        XCTAssertEqual(diary.summary.totals.kcal, 220.5)
        XCTAssertEqual(diary.summary.totals.proteinG, 5.2)
        XCTAssertEqual(diary.summary.totals.carbsG, 52.3)
        XCTAssertEqual(diary.summary.totals.fatG, 2.4)
        XCTAssertEqual(diary.summary.byMealKcal[NutritionDiary.Meal.breakfast.rawValue], 160.5)
        XCTAssertEqual(diary.meals[.breakfast]?.first?.name(in: "bg"), "Овес")
        XCTAssertEqual(diary.meals[.breakfast]?.first?.name(in: "en"), "Oats")
        XCTAssertEqual(diary.meals[.breakfast]?.first?.grams, 42.5)
        XCTAssertEqual(diary.meals[.snack]?.first?.name(in: "en"), "Тахан")
        XCTAssertNil(diary.meals[.snack]?.first?.grams)
        XCTAssertNil(diary.meals[.lunch])
    }

    func testFoodSubmissionKeepsReferencePortionAndIdentityAcrossRetry() throws {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let results = try decoder.decode([NutritionDiary.Food].self, from: Data("""
            [
              {"id": 40, "catalog_id": "usda_foundation:19", "name_bg": "Овес", "name_en": "Oats",
               "kcal": 380, "protein_g": 13, "carbs_g": 67, "fat_g": 7,
               "servings": [{"label": "cup", "grams": 80}, {"label": "cup", "grams": 90}]},
              {"id": null, "catalog_id": "usda_sr_legacy:25", "name_en": "Yogurt",
               "kcal": 144, "protein_g": 10, "carbs_g": 15, "fat_g": 4}
            ]
            """.utf8))
        XCTAssertEqual(results[0].name(in: "bg"), "Овес")
        XCTAssertEqual(results[0].portions.map(\.grams), [80])
        XCTAssertEqual(results[1].name(in: "bg"), "Yogurt")

        let stored = try XCTUnwrap(NutritionDiary.FoodLogWrite(day: "2026-12-09", meal: .breakfast,
                                                              food: results[0], amount: 1.5,
                                                              serving: results[0].portions.first))
        let restored = try JSONDecoder().decode(NutritionDiary.FoodLogWrite.self, from: JSONEncoder().encode(stored))
        let retry = try fields(restored)
        XCTAssertEqual(retry["food_id"] as? Int, 40)
        XCTAssertNil(retry["catalog_id"])
        XCTAssertEqual(retry["day"] as? String, "2026-12-09")
        XCTAssertEqual(retry["meal"] as? String, "breakfast")
        XCTAssertEqual(retry["grams"] as? Double, 120)
        XCTAssertEqual(retry["serving_label"] as? String, "cup")
        XCTAssertEqual(retry["quantity"] as? Double, 1.5)
        XCTAssertEqual(retry["client_id"] as? String, stored.submissionID)
        XCTAssertNotNil(UUID(uuidString: stored.submissionID))

        let catalog = try XCTUnwrap(NutritionDiary.FoodLogWrite(day: "2026-12-08", meal: .snack,
                                                               food: results[1], amount: 94.5, serving: nil))
        let plain = try fields(catalog)
        XCTAssertEqual(plain["catalog_id"] as? String, "usda_sr_legacy:25")
        XCTAssertNil(plain["food_id"])
        XCTAssertNil(plain["serving_label"])
        XCTAssertNil(plain["quantity"])
        XCTAssertEqual(plain["grams"] as? Double, 94.5)
        XCTAssertNil(NutritionDiary.FoodLogWrite(day: "2026-12-08", meal: .snack,
                                                food: results[1], amount: 5_000.1, serving: nil))
    }

    func testOnlyCodedErasureHasTerminalReceipt() throws {
        let erased = Data(#"{"code":"erased_client_id","detail":"Erased"}"#.utf8)
        XCTAssertThrowsError(try ClubAPI.validate(status: 409, body: erased)) {
            XCTAssertEqual($0 as? ClubError, .erasedClientID)
        }
        XCTAssertThrowsError(try ClubAPI.validate(status: 409, body: Data(#"{"detail":"Duplicate barcode"}"#.utf8))) {
            XCTAssertEqual($0 as? ClubError, .http(409))
        }
        XCTAssertThrowsError(try ClubAPI.validate(status: 422, body: erased)) {
            XCTAssertEqual($0 as? ClubError, .http(422))
        }
        XCTAssertNoThrow(try ClubAPI.validate(status: 201, body: Data()))
    }

    func testDiaryCompletionDateUsesTheExistingScopedRoute() throws {
        let session = try athlete(id: 7)
        let api = ClubAPI(server: session.server)
        XCTAssertEqual(try api.nutritionDayCompletionPath("2028-02-29", session: session),
                       "/api/me/nutrition/days/2028-02-29/complete")
        for day in ["2027-02-29", "2026-04-31", "2026-1-01", "2026/01/01", "2026-01-01/complete"] {
            XCTAssertThrowsError(try api.nutritionDayCompletionPath(day, session: session), day) {
                XCTAssertEqual($0 as? ClubError, .invalidResponse)
            }
        }
        let otherClub = try athlete(id: 7, server: "https://other.example")
        XCTAssertThrowsError(try api.nutritionDayCompletionPath("2026-12-09", session: otherClub))
    }

    @MainActor
    func testEntryDeletionRejectsAnotherAthleteOrDayBeforeNetworking() async throws {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let entry = try decoder.decode(NutritionDiary.Entry.self, from: Data("""
            {"id": 31, "athlete_id": 7, "day": "2026-12-09", "meal": "snack",
             "name_bg": "Тахан", "name_en": "", "grams": null, "kcal": 60.0, "client_id": "original-log"}
            """.utf8))
        XCTAssertEqual(entry.submissionID, "original-log")

        let owner = try athlete(id: 7)
        let api = ClubAPI(server: owner.server)
        for (session, day) in [(try athlete(id: 8), "2026-12-09"), (owner, "2026-12-08"),
                               (try athlete(id: 7, server: "https://other.example"), "2026-12-09")] {
            do {
                try await api.deleteNutritionEntry(entry, day: day, session: session)
                XCTFail("Accepted an out-of-scope diary deletion")
            } catch {
                XCTAssertEqual(error as? ClubError, .invalidResponse)
            }
        }
    }

    private func athlete(id: Int, server: String = "https://club.example") throws -> ClubSession {
        let response = Data(#"{"server":"\#(server)","token":"session-token","user":{"id":\#(id),"name":"Athlete","role":"athlete","clubId":1}}"#.utf8)
        return try JSONDecoder().decode(ClubSession.self, from: response)
    }

    private func fields(_ submission: NutritionDiary.FoodLogWrite) throws -> [String: Any] {
        try XCTUnwrap(try JSONSerialization.jsonObject(with: submission.payload()) as? [String: Any])
    }
}
