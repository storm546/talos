import Foundation
@testable import TalosCore
import XCTest

final class AthleteFeedbackTests: XCTestCase {
    func testReplyMatchesServerUnicodeLengthAndTrimsWhitespace() {
        XCTAssertEqual(AthleteComment.replyText("  Добре!\n"), "Добре!")
        XCTAssertNil(AthleteComment.replyText("\n "))
        let limit = String(repeating: "я", count: 1000)
        XCTAssertEqual(AthleteComment.replyText(limit), limit)
        XCTAssertNil(AthleteComment.replyText(limit + "\u{301}"))
    }

    func testPageRejectsOtherAthletesAndDuplicateComments() throws {
        let json = #"{"id":7,"athlete_id":12,"author_id":5,"author_name":"Coach","author_role":"coach","body":"Good work","created_at":"2026-07-14T10:20:30.123Z","jump_id":16,"session_id":null}"#
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let comment = try decoder.decode(AthleteComment.self, from: Data(json.utf8))
        XCTAssertEqual(try AthleteComment.checkedPage([comment], for: 12).first?.jumpId, 16)
        XCTAssertThrowsError(try AthleteComment.checkedPage([comment], for: 13))
        XCTAssertThrowsError(try AthleteComment.checkedPage([comment, comment], for: 12))
    }
}
