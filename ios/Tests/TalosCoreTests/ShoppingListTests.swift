import Foundation
import XCTest
@testable import TalosCore

final class ShoppingListTests: XCTestCase {
    func testManualEntryNormalizesSortsAndRejectsDuplicateNames() throws {
        var list = ShoppingList()
        try list.add("  Yogurt  ")
        try list.add("olive \t oil")
        try list.add("Овес")
        XCTAssertEqual(list.items.map(\.name), ["olive oil", "Yogurt", "Овес"])
        XCTAssertThrowsError(try list.add("OLIVE  OIL")) { error in
            XCTAssertEqual(error as? ShoppingList.AddError, .duplicate)
        }
        XCTAssertThrowsError(try list.add("овес")) { error in
            XCTAssertEqual(error as? ShoppingList.AddError, .duplicate)
        }

        list.setChecked(true, for: "Yogurt")
        list.setChecked(false, for: "Yogurt")
        list.setChecked(true, for: "olive oil")
        XCTAssertTrue(list.hasCheckedItems)
        list.removeChecked()
        XCTAssertEqual(list.items.map(\.name), ["Yogurt", "Овес"])
        XCTAssertFalse(list.hasCheckedItems)
    }

    func testListAndNameLimitsMatchAndroid() throws {
        var list = ShoppingList()
        for invalid in ["   \t", "milk\u{001B}"] {
            XCTAssertThrowsError(try list.add(invalid)) { error in
                XCTAssertEqual(error as? ShoppingList.AddError, .invalidName)
            }
        }
        try list.add(String(repeating: "🙂", count: 40))
        XCTAssertThrowsError(try list.add(String(repeating: "🙂", count: 41))) { error in
            XCTAssertEqual(error as? ShoppingList.AddError, .nameTooLong)
        }
        for index in 1..<ShoppingList.itemLimit {
            try list.add("Item \(index)")
        }
        XCTAssertThrowsError(try list.add("New item")) { error in
            XCTAssertEqual(error as? ShoppingList.AddError, .full)
        }
    }

    func testScopedStorageSurvivesFreshStoreAndLoginTokenChange() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let firstServer = try ClubAPI.serverURL("https://first.example")
        let secondServer = try ClubAPI.serverURL("https://second.example")
        let athlete = ClubUser(id: 7, name: "Athlete", role: "athlete", clubId: 1)
        let otherAthlete = ClubUser(id: 8, name: "Other athlete", role: "athlete", clubId: 1)
        let first = ClubSession(server: firstServer, user: athlete, token: "first-session")
        let refreshed = ClubSession(server: firstServer, user: athlete, token: "next-session")
        let other = ClubSession(server: firstServer, user: otherAthlete, token: "other-session")
        let otherClub = ClubSession(server: secondServer, user: athlete, token: "second-server-session")
        let store = ShoppingListStore(directory: directory)

        try store.update(for: nil) { try $0.add("Guest milk") }
        try store.update(for: first) { try $0.add("Account rice") }
        try store.update(for: first) { $0.setChecked(true, for: "Account rice") }
        try store.update(for: otherClub) { try $0.add("Second club eggs") }
        XCTAssertThrowsError(try store.update(for: first) { try $0.add("ACCOUNT RICE") })

        let reopened = ShoppingListStore(directory: directory)
        XCTAssertEqual(try reopened.load(for: nil).items.map(\.name), ["Guest milk"])
        XCTAssertEqual(try reopened.load(for: refreshed).items.map(\.name), ["Account rice"])
        XCTAssertTrue(try reopened.load(for: refreshed).hasCheckedItems)
        XCTAssertEqual(try reopened.load(for: otherClub).items.map(\.name), ["Second club eggs"])
        XCTAssertTrue(try reopened.load(for: other).items.isEmpty)
        try reopened.update(for: refreshed) { $0.removeChecked() }
        XCTAssertTrue(try reopened.load(for: first).items.isEmpty)
        XCTAssertEqual(try reopened.load(for: nil).items.map(\.name), ["Guest milk"])
        XCTAssertEqual(try reopened.load(for: otherClub).items.map(\.name), ["Second club eggs"])
    }
}
