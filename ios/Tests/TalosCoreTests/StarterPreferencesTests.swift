import XCTest
@testable import TalosCore

final class StarterPreferencesTests: XCTestCase {
    private func decode(_ json: String) throws -> StarterPreferences {
        try JSONDecoder().decode(StarterPreferences.self, from: Data(json.utf8))
    }

    func testDefaults() {
        let p = StarterPreferences()
        XCTAssertEqual(p.age, .unspecified)
        XCTAssertFalse(p.movementPlan || p.foodPlan || p.simpleToday || p.done)
        XCTAssertTrue(p.topics.isEmpty)
        XCTAssertFalse(p.untrackedMovement)
    }

    func testRawValuesMatchAndroidKeys() {
        XCTAssertEqual(StarterTopic.allCases.map(\.rawValue).sorted(), [
            "asthma", "celiac", "chronic_kidney_disease", "diabetes", "eating_disorder",
            "food_allergy", "hypertension", "joint_pain", "lactose_intolerance", "pregnancy",
        ])
        XCTAssertEqual(StarterPreferences.AgeBand.allCases.map(\.rawValue),
                       ["unspecified", "minor", "adult", "older"])
    }

    func testSerializedShapeAndRoundTrip() throws {
        var p = StarterPreferences()
        p.age = .older
        p.movementPlan = true
        p.simpleToday = true
        p.done = true
        p.topics = [.pressure, .eatingDisorder]
        let json = try JSONEncoder().encode(p)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: json) as? [String: Any])
        XCTAssertEqual(object["age"] as? String, "older")
        XCTAssertEqual(object["condition_topics"] as? [String], ["eating_disorder", "hypertension"])
        XCTAssertEqual(object["enabled"] as? Bool, true)
        XCTAssertEqual(object["food_plan"] as? Bool, false)
        XCTAssertEqual(try JSONDecoder().decode(StarterPreferences.self, from: json), p)
        XCTAssertTrue(p.untrackedMovement)
    }

    func testLegacyAndUnknownDataDecodeGracefully() throws {
        XCTAssertEqual(try decode("{}"), StarterPreferences())
        XCTAssertEqual(try decode("[]"), StarterPreferences())
        let p = try decode("""
        {"age":"teen","movement_plan":"yes","food_plan":true,"future":1,
         "condition_topics":["asthma","unknown",7,"celiac"],"done":true}
        """)
        XCTAssertEqual(p.age, .unspecified)
        XCTAssertFalse(p.movementPlan)
        XCTAssertTrue(p.foodPlan && p.done)
        XCTAssertEqual(p.topics, [.asthma, .celiac])
        XCTAssertEqual(try decode(#"{"condition_topics":"asthma","age":"minor"}"#).age, .minor)
    }

    /// Mirrors ClubAPI.request decoding (convertFromSnakeCase) for the age-band response.
    private func decodeAgeBand(_ json: String) throws -> StarterClubAgeBand {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(StarterClubAgeBand.self, from: Data(json.utf8))
    }

    func testClubAgeBandDecodesUnder18TrueFalseAndAbsent() throws {
        XCTAssertEqual(try decodeAgeBand(#"{"id":7,"under_18":true}"#).under18, true)
        XCTAssertEqual(try decodeAgeBand(#"{"id":7,"under_18":false}"#).under18, false)
        XCTAssertNil(try decodeAgeBand(#"{"id":7}"#).under18)
        XCTAssertNil(try decodeAgeBand(#"{"id":7,"under_18":null}"#).under18)
    }

    func testClubNutritionTargetDecodesAthleteAndUnder18Only() throws {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let target = try decoder.decode(StarterClubTargetAgeBand.self,
                                        from: Data(#"{"athlete_id":7,"under_18":true,"target":{"kcal":2250}}"#.utf8))
        XCTAssertEqual(target.athleteId, 7)
        XCTAssertEqual(target.under18, true)
        let absent = try decoder.decode(StarterClubTargetAgeBand.self, from: Data(#"{"athlete_id":7}"#.utf8))
        XCTAssertNil(absent.under18)
    }
}
