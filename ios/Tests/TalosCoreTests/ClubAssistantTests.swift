import Foundation
import XCTest
@testable import TalosCore

final class ClubAssistantTests: XCTestCase {
    func testProposalRequiresEveryConsequenceToBeReadable() throws {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let source = """
        {"proposal_id":"fixture","expires_at":1800000000,"actions":[{"human_summary":" Save weight for today. "},
          {"human_summary":" Notify the coach and include this note. "}]}
        """
        let complete = try decoder.decode(ClubAssistant.Proposal.self, from: Data(source.utf8))
        XCTAssertEqual(complete.summaries, ["Save weight for today.", "Notify the coach and include this note."])
        XCTAssertTrue(complete.isReviewable)
        let partial = source.replacingOccurrences(of: " Notify the coach and include this note. ", with: " ")
        let incomplete = try decoder.decode(ClubAssistant.Proposal.self, from: Data(partial.utf8))
        XCTAssertEqual(incomplete.summaries, ["Save weight for today.", nil])
        XCTAssertFalse(incomplete.isReviewable)
    }

    func testHelperDisplaysModelReplyAsPlainTextAndRoundsRequestWait() throws {
        XCTAssertEqual(ClubAssistant.displayReply("## Today\n- **Squats**\n| Program | Sets |\n| --- | --- |"),
                       "Today\nSquats\n| Program | Sets |\n")
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let data = Data(#"{"remaining":0,"limit":20,"next_slot_seconds":61}"#.utf8)
        XCTAssertEqual(try decoder.decode(ClubAssistant.Usage.self, from: data).nextSlotMinutes, 2)
    }
}
