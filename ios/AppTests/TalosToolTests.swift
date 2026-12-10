import Foundation
@testable import Talos
import XCTest

final class TalosToolTests: XCTestCase {
    func testToolLinksUseStableAndroidKeysAndIgnoreParameters() throws {
        XCTAssertEqual(TalosTool.formHistory.rawValue, "form_history")
        XCTAssertEqual(TalosTool.jumpHistory.rawValue, "jump_history")
        XCTAssertEqual(TalosTool.scanFood.rawValue, "scan_food")
        XCTAssertEqual(TalosTool.mealText.rawValue, "ai_entry")
        for tool in TalosTool.allCases {
            let key = tool.rawValue
            let link = try XCTUnwrap(URL(string: "talos://tool/\(key)?athlete_id=999"))
            XCTAssertEqual(TalosTool.link(link), tool, key)
        }
        for link in ["talos://tool", "talos://tool/no-such-tool", "talos://tool/timer%2Fjunk"] {
            XCTAssertEqual(TalosTool.link(try XCTUnwrap(URL(string: link))), .today)
        }
        for link in ["https://tool/timer", "talos://other/timer", "talos://user@tool/timer", "talos://tool:42/timer"] {
            XCTAssertNil(TalosTool.link(try XCTUnwrap(URL(string: link))))
        }
    }

    func testAthleteToolsCheckRoleAndQuickActionsUseSameDestinations() {
        let athleteTools: [TalosTool] = [.checkin, .feedback, .readiness, .formHistory, .jumpHistory, .workout,
                                          .scanFood, .body, .weight, .records, .load, .photo, .mealText, .recipes, .cook, .plans]
        for tool in athleteTools {
            XCTAssertEqual(tool.access(role: nil), .signIn)
            XCTAssertEqual(tool.access(role: "athlete"), .open)
            XCTAssertEqual(tool.access(role: "coach"), .athleteRequired)
        }
        XCTAssertEqual(TalosTool.timer.access(role: nil), .open)
        XCTAssertEqual(TalosTool.form.access(role: nil), .open)
        XCTAssertEqual(TalosTool.nutrition.access(role: nil), .open)
        XCTAssertEqual(TalosTool.cardio.access(role: nil), .open)
        XCTAssertEqual(TalosTool.cardio.tab, .technique)
        XCTAssertEqual(TalosTool.body.tab, .profile)
        XCTAssertEqual(TalosTool.weight.tab, .profile)
        XCTAssertEqual(TalosTool.records.tab, .training)
        XCTAssertEqual(TalosTool.plans.tab, .training)
        XCTAssertEqual(TalosTool.load.tab, .training)
        XCTAssertEqual(TalosTool.leaderboard.tab, .profile)
        XCTAssertEqual(TalosTool.leaderboard.access(role: nil), .signIn)
        XCTAssertEqual(TalosTool.leaderboard.access(role: "athlete"), .open)
        XCTAssertEqual(TalosTool.leaderboard.access(role: "coach"), .open)
        XCTAssertEqual(TalosTool.sessions.tab, .profile)
        XCTAssertEqual(TalosTool.sessions.access(role: nil), .signIn)
        XCTAssertEqual(TalosTool.sessions.access(role: "athlete"), .open)
        XCTAssertEqual(TalosTool.assistant.tab, .profile)
        XCTAssertEqual(TalosTool.assistant.access(role: nil), .signIn)
        XCTAssertEqual(TalosTool.assistant.access(role: "athlete"), .open)
        XCTAssertEqual(TalosTool.assistant.access(role: "coach"), .open)

        for tool in [TalosTool.checkin, .workout, .scanFood, .timer] {
            XCTAssertEqual(TalosTool.shortcut("cloud.stormlabs.talos.tool.\(tool.rawValue)"), tool)
        }
        XCTAssertNil(TalosTool.shortcut("cloud.stormlabs.talos.tool.jump"))
    }

    func testTechniqueRoutesKeepTheHubOnTheGuestBackStack() {
        for tool in TalosTool.allCases where tool.tab == .technique {
            let guest = tool.route(signedIn: false)
            XCTAssertEqual(guest.tab, .training)
            XCTAssertEqual(guest.path, tool == .technique ? [.technique] : [.technique, tool])
            let signedIn = tool.route(signedIn: true)
            XCTAssertEqual(signedIn.tab, .technique)
            XCTAssertEqual(signedIn.path, tool == .technique ? [] : [tool])
        }
        XCTAssertEqual(TalosTool.nutrition.route(signedIn: false).path, [])
        XCTAssertEqual(TalosTool.timer.route(signedIn: false).path, [.timer])
    }
}
