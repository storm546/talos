import Foundation
import XCTest
@testable import TalosCore

final class TodayWidgetSnapshotTests: XCTestCase {
    func testWatchFindingBeatsEarlierGoodAndOnlyTitleIsKept() throws {
        let widget = try XCTUnwrap(project(findings: """
        [{"title":"Fine","text":"Private good","tone":"good"},
         {"title":" Sleep short ","text":"Private watch","tone":"watch"},
         {"title":"Other","text":"x","tone":"watch"}]
        """))
        XCTAssertEqual(widget.findingTitle, "Sleep short")
        XCTAssertEqual(try project(findings: #"[{"title":"Fine","text":"t","tone":"good"},{"title":"N","text":"t"}]"#)?.findingTitle, "Fine")
        XCTAssertNil(try project(findings: #"[{"title":"N","text":"t"}]"#)?.findingTitle)
    }

    func testProjectionKeepsNoIdentityOrBodyText() throws {
        let widget = try XCTUnwrap(project(findings: #"[{"title":"Watch","text":"SECRET-BODY","tone":"watch"}]"#))
        let json = String(decoding: try JSONEncoder().encode(widget), as: UTF8.self)
        for leaked in ["SECRET-BODY", "session-token", "club.example", "Athlete", "owner", "unread", "Main gym"] {
            XCTAssertFalse(json.contains(leaked), leaked)
        }
        XCTAssertEqual(widget.readiness, "good")
        XCTAssertEqual(widget.checkedIn, true)
        XCTAssertEqual(widget.eatenKcal, 1200)
        XCTAssertEqual(widget.targetKcal, 2400)
        XCTAssertNil(try project(status: "mystery")?.readiness)
        XCTAssertNil(try project(target: "0")?.targetKcal)
        XCTAssertNil(try project(target: "-5")?.targetKcal)
    }

    func testStaleDayIsRejectedAtLocalMidnight() throws {
        let widget = try XCTUnwrap(project())
        let zone = try XCTUnwrap(TimeZone(identifier: "Europe/Sofia"))
        func at(_ iso: String) throws -> Date { try Date.ISO8601FormatStyle().parse(iso) }
        XCTAssertTrue(widget.isCurrent(at: try at("2026-12-09T00:00:00+02:00"), timeZone: zone))
        XCTAssertTrue(widget.isCurrent(at: try at("2026-12-09T23:59:59+02:00"), timeZone: zone))
        XCTAssertFalse(widget.isCurrent(at: try at("2026-12-10T00:00:00+02:00"), timeZone: zone))
        XCTAssertFalse(widget.isCurrent(at: try at("2026-12-08T23:59:59+02:00"), timeZone: zone))
    }

    func testLanguageAndDayMustMatchTheSnapshotScope() throws {
        XCTAssertEqual(try project(language: "bg")?.language, "bg")
        XCTAssertNil(TodaySnapshot.Scope(session: try session(), day: "2026-12-09", language: "fr"))
    }

    private func project(findings: String = "[]", status: String = "good", target: String = "2400",
                         language: String = "en") throws -> TodayWidgetSnapshot? {
        let scope = try XCTUnwrap(TodaySnapshot.Scope(session: session(), day: "2026-12-09", language: language))
        let body = Data(#"""
        {"day":"2026-12-09","language":"\#(language)","role":"athlete","findings":\#(findings),"unread":2,
         "readiness":{"status":"\#(status)","factors":[]},"checkin":{"done":true,"out_of":5},
         "nutrition":{"eaten":{"kcal":1200},"target":{"kcal":\#(target)},"logs":3},
         "next_session":{"id":38,"title":"Jump","starts_at":"2026-12-10T09:00:00+02:00","place":"Main gym","test":"cmj"}}
        """#.utf8)
        return TodayWidgetSnapshot(snapshot: try TodaySnapshot(scope: scope, response: body))
    }

    private func session() throws -> ClubSession {
        try JSONDecoder().decode(ClubSession.self, from: Data(
            #"{"server":"https://club.example","token":"session-token","user":{"id":4,"name":"Athlete","role":"athlete","clubId":1}}"#.utf8))
    }
}
