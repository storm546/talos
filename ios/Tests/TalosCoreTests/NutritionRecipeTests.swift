import Foundation
@testable import TalosCore
import XCTest

final class NutritionRecipeTests: XCTestCase {
    func testRecipeDecodesServerPortionsAndLogsActualServingWeight() throws {
        let response = """
        {"id":5,"owner_id":2,"club_id":1,"food_id":9,"name":"Porridge","servings_count":4,
         "total_grams":600,"serving_grams":150,
         "per_serving":{"kcal":180,"protein_g":9,"carbs_g":30,"fat_g":3},
         "per_100g":{"kcal":120,"protein_g":6,"carbs_g":20,"fat_g":2},
         "items":[{"food_id":3,"name_bg":"Овес","grams":300,"kcal":720}]}
        """
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let recipe = try decoder.decode(NutritionRecipe.self, from: Data(response.utf8))
        XCTAssertEqual(recipe.food.id, .stored(9))
        XCTAssertEqual(recipe.food.kcal, 120)
        XCTAssertEqual(recipe.food.name(in: "bg"), "Porridge")
        let serving = try XCTUnwrap(recipe.food.portions.first(where: { $0.label == "serving" }))
        let write = try XCTUnwrap(NutritionDiary.FoodLogWrite(day: "2026-12-09", meal: .breakfast,
                                                              food: recipe.food, amount: 1.5, serving: serving))
        XCTAssertEqual(write.grams, 225)
        XCTAssertEqual(write.servingLabel, "serving")
    }

    func testRecipeDraftSendsOneReferencePerIngredient() throws {
        let stored = try XCTUnwrap(NutritionRecipe.Draft.Ingredient(reference: .stored(7), grams: 60))
        let catalogue = try XCTUnwrap(NutritionRecipe.Draft.Ingredient(reference: .catalog("usda:81"), grams: 120))
        XCTAssertNil(NutritionRecipe.Draft.Ingredient(reference: .stored(1), grams: 0))
        XCTAssertNil(NutritionRecipe.Draft(name: "Food", servingsCount: 0, items: [stored]))
        let draft = try XCTUnwrap(NutritionRecipe.Draft(name: " Porridge ", servingsCount: 2, items: [stored, catalogue]))
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        let payload = try XCTUnwrap(JSONSerialization.jsonObject(with: encoder.encode(draft)) as? [String: Any])
        let ingredients = try XCTUnwrap(payload["items"] as? [[String: Any]])
        XCTAssertEqual(payload["name"] as? String, "Porridge")
        XCTAssertEqual(payload["servings_count"] as? Int, 2)
        XCTAssertEqual(ingredients[0]["food_id"] as? Int, 7)
        XCTAssertNil(ingredients[0]["catalog_id"])
        XCTAssertNil(ingredients[1]["food_id"])
        XCTAssertEqual(ingredients[1]["catalog_id"] as? String, "usda:81")
    }
}
