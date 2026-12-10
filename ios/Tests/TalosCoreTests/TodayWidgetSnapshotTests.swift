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

    func testWidgetCheckInLinkParsesAndIsScopedToGrant() throws {
        let nonce = "6F1C0E2A-1B7D-4E54-9C3A-0D5B7A1E2F10"
        let widget = try XCTUnwrap(project(nonce: nonce))
        let url = try XCTUnwrap(widget.checkInURL)
        let link = try XCTUnwrap(WidgetCheckInLink(url: url))
        XCTAssertEqual(link, WidgetCheckInLink(nonce: nonce, day: "2026-12-09"))
        let grant = WidgetLinkGrant(nonce: nonce, owner: "o#4", day: "2026-12-09")
        XCTAssertTrue(link.isAuthorized(by: grant, owner: "o#4", today: "2026-12-09"))
        XCTAssertFalse(link.isAuthorized(by: grant, owner: "o#5", today: "2026-12-09"))
        XCTAssertFalse(link.isAuthorized(by: grant, owner: nil, today: "2026-12-09"))
        XCTAssertFalse(link.isAuthorized(by: nil, owner: "o#4", today: "2026-12-09"))
        XCTAssertFalse(link.isAuthorized(by: grant, owner: "o#4", today: "2026-12-10"))
        let newer = WidgetLinkGrant(nonce: UUID().uuidString, owner: "o#4", day: "2026-12-09")
        XCTAssertFalse(link.isAuthorized(by: newer, owner: "o#4", today: "2026-12-09"))
        for bad in ["talos://tool/checkin", "talos://widget-checkin", "talos://widget-checkin?nonce=x&day=2026-12-09",
                    "talos://widget-checkin?nonce=\(nonce)&day=today", "talos://widget-checkin?nonce=\(nonce)&day=2026-12-09&a=1",
                    "https://widget-checkin?nonce=\(nonce)&day=2026-12-09", "talos://u@widget-checkin?nonce=\(nonce)&day=2026-12-09"] {
            XCTAssertNil(WidgetCheckInLink(url: try XCTUnwrap(URL(string: bad))), bad)
        }
    }

    func testLegacyProjectionWithoutNonceDecodesAndHasNoLink() throws {
        let json = String(decoding: try JSONEncoder().encode(try XCTUnwrap(project(nonce: nil))), as: UTF8.self)
        XCTAssertFalse(json.contains("linkNonce"))
        let decoded = try JSONDecoder().decode(TodayWidgetSnapshot.self, from: Data(json.utf8))
        XCTAssertNil(decoded.linkNonce)
        XCTAssertNil(decoded.checkInURL)
        XCTAssertNotNil(try project()?.linkNonce)
    }

    func testHiddenCardsSuppressTheirWidgetFields() throws {
        let findings = #"""
        [{"title":"Sleep","text":"t","tone":"watch","card":"sleep"},
         {"title":"Untagged","text":"t","tone":"watch"},
         {"title":"Mystery","text":"t","tone":"watch","card":"zzz"},
         {"title":"Steps","text":"t","tone":"good","card":"steps"}]
        """#
        let shown = try XCTUnwrap(project(findings: findings))
        XCTAssertEqual(shown.findingTitle, "Sleep")
        XCTAssertNotNil(shown.checkInURL)
        XCTAssertEqual(shown.readinessVisible, true)
        let old = try JSONSerialization.jsonObject(with: JSONEncoder().encode(shown)) as? [String: Any] ?? [:]
        var legacy = old
        legacy["readinessVisible"] = nil
        let decoded = try JSONDecoder().decode(TodayWidgetSnapshot.self, from: JSONSerialization.data(withJSONObject: legacy))
        XCTAssertNil(decoded.readinessVisible)
        for card in [TodayCard.readiness, .sleep, .checkIn] {
            XCTAssertNil(try project(hidden: [card])?.readiness, card.rawValue)
            XCTAssertEqual(try project(hidden: [card])?.readinessVisible, false, card.rawValue)
        }
        let noCheckIn = try XCTUnwrap(project(hidden: [.checkIn]))
        XCTAssertNil(noCheckIn.checkedIn)
        XCTAssertNil(noCheckIn.checkInURL)
        let noFood = try XCTUnwrap(project(hidden: [.nutrition]))
        XCTAssertNil(noFood.eatenKcal)
        XCTAssertNil(noFood.targetKcal)
        XCTAssertEqual(noFood.readiness, "good")
        XCTAssertEqual(try project(findings: findings, hidden: [.sleep])?.findingTitle, "Steps")
        XCTAssertNil(try project(findings: findings, hidden: [.sleep, .steps])?.findingTitle)
    }

    private func project(findings: String = "[]", status: String = "good", target: String = "2400",
                         language: String = "en", nonce: String? = UUID().uuidString,
                         hidden: Set<TodayCard> = []) throws -> TodayWidgetSnapshot? {
        let scope = try XCTUnwrap(TodaySnapshot.Scope(session: session(), day: "2026-12-09", language: language))
        let body = Data(#"""
        {"day":"2026-12-09","language":"\#(language)","role":"athlete","findings":\#(findings),"unread":2,
         "readiness":{"status":"\#(status)","factors":[]},"checkin":{"done":true,"out_of":5},
         "nutrition":{"eaten":{"kcal":1200},"target":{"kcal":\#(target)},"logs":3},
         "next_session":{"id":38,"title":"Jump","starts_at":"2026-12-10T09:00:00+02:00","place":"Main gym","test":"cmj"}}
        """#.utf8)
        return TodayWidgetSnapshot(snapshot: try TodaySnapshot(scope: scope, response: body), linkNonce: nonce, hidden: hidden)
    }

    private func session() throws -> ClubSession {
        try JSONDecoder().decode(ClubSession.self, from: Data(
            #"{"server":"https://club.example","token":"session-token","user":{"id":4,"name":"Athlete","role":"athlete","clubId":1}}"#.utf8))
    }
}
