import Foundation
import XCTest
@testable import TalosCore

final class StarterConditionMatchingTests: XCTestCase {
    private let server = URL(string: "https://club.example")!

    private func session(role: String = "athlete", server: URL? = nil) -> ClubSession {
        ClubSession(server: server ?? self.server,
                    user: ClubUser(id: 7, name: "Fixture", role: role, clubId: 1),
                    token: "fixture-token")
    }

    private func body(_ text: String, session: ClubSession? = nil) throws -> [String: Any] {
        let data = try StarterConditionMatching.requestBody(text, session: session ?? self.session(), server: server)
        return try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    private func decodeResponse(_ source: String) throws -> StarterConditionMatching.Response {
        try JSONDecoder().decode(StarterConditionMatching.Response.self, from: Data(source.utf8))
    }

    func testPathIsTheServerRoute() {
        XCTAssertEqual(StarterConditionMatching.path, "/api/me/starter/condition-match")
    }

    func testBodyTrimsTextAndSendsConsentTrue() throws {
        let sent = try body("  I have asthma.\n")
        XCTAssertEqual(sent["text"] as? String, "I have asthma.")
        XCTAssertEqual(sent["consent"] as? Bool, true)
        XCTAssertEqual(Set(sent.keys), ["text", "consent"])
    }

    func testBodyRejectsServerMismatchAndNonAthleteRole() {
        let other = URL(string: "https://other.example")!
        XCTAssertThrowsError(try body("asthma", session: session(server: other)))
        XCTAssertThrowsError(try body("asthma", session: session(role: "coach")))
        XCTAssertThrowsError(try body("asthma", session: session(role: "Athlete")))
    }

    func testBodyRejectsEmptyAndBlankText() {
        XCTAssertThrowsError(try body(""))
        XCTAssertThrowsError(try body(" \n\t "))
    }

    func testBodyAcceptsOneScalarAndExactlyMaxScalars() throws {
        XCTAssertEqual(try body("a")["text"] as? String, "a")
        let max = String(repeating: "a", count: StarterConditionMatching.maxScalars)
        XCTAssertEqual(try body(max)["text"] as? String, max)
    }

    func testBodyRejectsOneScalarOverMaxAndCountsScalarsNotCharacters() throws {
        let over = String(repeating: "a", count: StarterConditionMatching.maxScalars + 1)
        XCTAssertThrowsError(try body(over))
        // "e" + combining acute is one Character but two scalars: 150 pairs is exactly 300 scalars.
        let pair = "e\u{301}"
        XCTAssertEqual(try body(String(repeating: pair, count: 150))["text"] as? String,
                       String(repeating: pair, count: 150))
        XCTAssertThrowsError(try body(String(repeating: pair, count: 151)))
    }

    func testBodyLengthIsMeasuredAfterTrimming() throws {
        let padded = " " + String(repeating: "a", count: StarterConditionMatching.maxScalars) + " "
        XCTAssertEqual(try body(padded)["text"] as? String,
                       String(repeating: "a", count: StarterConditionMatching.maxScalars))
    }

    func testResponseDecodesCatalogueIDsInCatalogueOrder() throws {
        let response = try decodeResponse(#"{"matches":["asthma","diabetes"]}"#)
        XCTAssertEqual(try StarterConditionMatching.topics(from: response), [.diabetes, .asthma])
    }

    func testEmptyMatchesIsValid() throws {
        let response = try decodeResponse(#"{"matches":[]}"#)
        XCTAssertEqual(try StarterConditionMatching.topics(from: response), [])
    }

    func testResponseRejectsExtraKeysAndWrongShape() {
        XCTAssertThrowsError(try decodeResponse(#"{"matches":[],"extra":[]}"#))
        XCTAssertThrowsError(try decodeResponse(#"{"other":[]}"#))
        XCTAssertThrowsError(try decodeResponse(#"["diabetes"]"#))
        XCTAssertThrowsError(try decodeResponse(#"{"matches":"diabetes"}"#))
        XCTAssertThrowsError(try decodeResponse(#"{"matches":[1]}"#))
    }

    func testTopicsRejectUnknownNonCanonicalAndDuplicateIDs() throws {
        for matches in [#"["unknown"]"#, #"["Diabetes"]"#, #"[" asthma"]"#, #"["diabetes","diabetes"]"#,
                        #"["eating-disorder"]"#] {
            let response = try decodeResponse(#"{"matches":\#(matches)}"#)
            XCTAssertThrowsError(try StarterConditionMatching.topics(from: response), matches)
        }
    }

    func testEveryCatalogueIDIsAcceptedAndMatchesStarterTopicRawValues() throws {
        // Server catalogue keys, in server order.
        let ids = ["diabetes", "food_allergy", "celiac", "joint_pain", "pregnancy", "eating_disorder",
                   "hypertension", "chronic_kidney_disease", "asthma", "lactose_intolerance"]
        XCTAssertEqual(StarterTopic.allCases.map(\.rawValue).sorted(), ids.sorted())
        let response = try decodeResponse(#"{"matches":["\#(ids.joined(separator: "\",\""))"]}"#)
        XCTAssertEqual(try StarterConditionMatching.topics(from: response), StarterTopic.allCases)
    }
}
