import Foundation
@testable import TalosCore
import XCTest

final class MealPhotoTests: XCTestCase {
    func testTextMealKeepsCatalogChoicesAndRequiresSelectingEstimates() throws {
        let response = """
        {"estimated":true,"items":[
          {"text":"oats","grams":80,"estimate_per100g":{"calories":390,"protein":12,"carbs":65,"fat":8},
           "match":{"id":4,"name_bg":"Овес","name_en":"Oats","kcal":370,"protein_g":13,"carbs_g":61,"fat_g":7},
           "entry":{"day":"2026-12-09","meal":"lunch","food_id":4,"grams":80}},
          {"text":"seasoning","grams":0.5,"estimate_per100g":{"calories":200,"protein":5,"carbs":15,"fat":5},
           "match":null,"entry":{"day":"2026-12-09","meal":"lunch","label":"seasoning","kcal":1}}
        ]}
        """
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let proposal = try decoder.decode(MealTextProposal.self, from: Data(response.utf8))
        let review = try proposal.review(day: "2026-12-09", meal: .lunch, language: "bg")
        XCTAssertEqual(review.rows.map(\.picked), [true, false])
        XCTAssertEqual(review.rows[0].name, "Овес")
        XCTAssertEqual(review.rows[0].kcalPer100, "370.0")
        let estimated = try review.rows[1].payload(day: review.day, meal: review.meal)
        XCTAssertEqual(estimated["kcal"] as? Double, 1)
        XCTAssertThrowsError(try proposal.review(day: "2026-12-10", meal: .lunch, language: "en"))
        XCTAssertThrowsError(try proposal.review(day: "2026-12-09", meal: .dinner, language: "en"))
    }

    @MainActor
    func testReviewPersistsEditsAndQueuesOnlyConfirmedRowsWithSameIDs() async throws {
        let response = """
        [{"label":"Rice","label_bg":"Ориз","grams":100,"kcal":130,"protein_g":2.5,"carbs_g":29,"fat_g":0.2,
          "confidence":0.73,"source":"estimate"},
         {"label":"Beans","food_id":37,"name_en":"Beans","grams":200,"kcal":210,"protein_g":9,"carbs_g":33,"fat_g":2,
          "confidence":0.8,"source":"catalogue"}]
        """
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let rows = try decoder.decode([MealPhotoSuggestion].self, from: Data(response.utf8))
        var draft = ReviewedMeal(day: "2026-12-09", meal: .dinner, suggestions: rows, language: "bg")
        draft.rows[0].grams = "150"
        draft.rows[1].picked = false
        let restored = try JSONDecoder().decode(ReviewedMeal.self, from: JSONEncoder().encode(draft))
        XCTAssertEqual(restored, draft)
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: path) }
        let queue = FoodLogQueue { _ in path }
        let session = try ClubSession(server: ClubAPI.serverURL("https://club.example"),
                                      user: ClubUser(id: 5, name: "Fixture", role: "athlete", clubId: 1), token: "fixture")
        let first = try queue.enqueueMealReview(restored, for: session)
        let second = try queue.enqueueMealReview(restored, for: session)
        XCTAssertEqual(first.id, second.id)
        XCTAssertEqual(first.body, second.body)
        let request = try XCTUnwrap(JSONSerialization.jsonObject(with: second.body) as? [String: [[String: Any]]])
        let entries = try XCTUnwrap(request["entries"])
        XCTAssertEqual(entries.count, 1)
        XCTAssertEqual(entries[0]["label"] as? String, "Ориз")
        XCTAssertEqual(entries[0]["kcal"] as? Double, 195)
        XCTAssertEqual(entries[0]["meal"] as? String, "dinner")
        XCTAssertEqual(entries[0]["client_id"] as? String, draft.rows[0].id.uuidString.lowercased())
    }
}
