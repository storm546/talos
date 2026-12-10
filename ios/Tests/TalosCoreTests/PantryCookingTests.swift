import Foundation
@testable import TalosCore
import XCTest

final class PantryCookingTests: XCTestCase {
    func testStoreRequestSendsRoundedCoordinatesOnly() throws {
        let point = try XCTUnwrap(PantryCooking.Location(latitude: 42.69774, longitude: 23.32189))
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(point)) as? [String: Double])
        XCTAssertEqual(body, ["lat": 42.70, "lon": 23.32])
        XCTAssertNil(PantryCooking.Location(latitude: .nan, longitude: 23.32))
        XCTAssertNil(PantryCooking.Location(latitude: 100, longitude: 23.32))
    }

    func testPartialIdeaSavesOnlyMatchedIngredientsWithServerPortions() throws {
        let sample = """
        {"name":"Warm oats","minutes":10,"servings":2,"steps":["Simmer the oats"],"missing":["Cinnamon"],
         "nutrition_complete":false,"per_serving":{"kcal":240,"protein_g":9,"carbs_g":40,"fat_g":3},
         "ingredients":[
           {"label":"Oats","grams":100,"from_pantry":true,"food_id":2,"catalog_id":null},
           {"label":"Cinnamon","grams":2,"from_pantry":false,"food_id":null,"catalog_id":null}
         ]}
        """
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let idea = try decoder.decode(PantryCooking.Idea.self, from: Data(sample.utf8))
        let draft = try XCTUnwrap(idea.recipeDraft)
        XCTAssertFalse(idea.nutritionComplete)
        XCTAssertEqual(idea.missing, ["Cinnamon"])
        XCTAssertEqual(draft.servingsCount, 2)
        XCTAssertEqual(draft.items.count, 1)
        XCTAssertEqual(draft.items.first?.foodId, 2)
        XCTAssertEqual(draft.items.first?.grams, 100)
    }
}
