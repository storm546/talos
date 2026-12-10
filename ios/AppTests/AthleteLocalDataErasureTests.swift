import CryptoKit
import Foundation
@testable import Talos
import TalosCore
import XCTest

final class AthleteLocalDataErasureTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("athlete-erasure-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        // The root is a unique temp directory created by setUp, so removing it is scoped to this test.
        if FileManager.default.fileExists(atPath: root.path) {
            try FileManager.default.removeItem(at: root)
        }
    }

    private func digest(_ value: String) -> String {
        SHA256.hash(data: Data(value.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    private func session(userID: Int) throws -> ClubSession {
        // ClubSession and ClubUser memberwise initializers are internal to TalosCore, so decode through the public Codable API.
        let json = #"{"server":"https://club.example","user":{"id":\#(userID),"name":"Athlete \#(userID)","role":"athlete","clubId":1},"token":"token-\#(userID)"}"#
        return try JSONDecoder().decode(ClubSession.self, from: Data(json.utf8))
    }

    @discardableResult
    private func write(_ relativePath: String, contents: String = "{}") throws -> URL {
        let url = root.appendingPathComponent(relativePath)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(contents.utf8).write(to: url)
        return url
    }

    private func exists(_ url: URL) -> Bool {
        FileManager.default.fileExists(atPath: url.path)
    }

    @MainActor
    func testRemovesOnlyExactOwnerPaths() throws {
        let owned = try session(userID: 7)
        let other = try session(userID: 8)
        let mine = digest(owned.owner)
        let theirs = digest(other.owner)
        let guest = digest("guest")

        let ownFiles = try AthleteLocalDataErasure.fileNamespaces.map { try write("\($0)/\(mine).json") }
        let ownDirectories = try AthleteLocalDataErasure.directoryNamespaces.map { try write("\($0)/\(mine)/entry.bin") }
        let ownStarterPreferences = try write("StarterPreferences/\(digest("account\n" + owned.owner)).json")

        let foreign = try AthleteLocalDataErasure.fileNamespaces.map { try write("\($0)/\(theirs).json") }
        let guestFile = try write("StrengthWorkouts/\(guest).json")
        // Bare-owner starter path is not the account-scoped key the store reads, so it is not this owner's file.
        let unscopedStarter = try write("StarterPreferences/\(mine).json")
        // Sibling names around the exact owner hash must not match.
        let siblings = [
            try write("StrengthWorkouts/\(mine).json.bak"),
            try write("StrengthWorkouts/\(mine)-copy.json"),
        ]

        let removed = try AthleteLocalDataErasure.erase(session: owned, supportRoot: root)

        XCTAssertEqual(removed.count, ownFiles.count + ownDirectories.count + 1)
        for url in ownFiles + ownDirectories + [ownStarterPreferences] {
            XCTAssertFalse(exists(url), url.path)
        }
        for url in foreign + siblings + [guestFile, unscopedStarter] {
            XCTAssertTrue(exists(url), url.path)
        }
    }

    @MainActor
    func testMealDraftsRemovedOnlyWhenDayReproducesOwnerName() throws {
        let owned = try session(userID: 7)
        let other = try session(userID: 8)
        let day = "2026-12-09"

        let photo = try write("MealPhotoReviews/\(digest(owned.owner + "\n" + day)).json", contents: #"{"day":"2026-12-09"}"#)
        let text = try write("MealTextReviews/\(digest(owned.owner + "\n" + day)).json", contents: #"{"day":"2026-12-09"}"#)
        // Name is the digest for a different day than the content says: not proven, keep it.
        let mismatched = try write("MealTextReviews/\(digest(owned.owner + "\n2026-12-10")).json", contents: #"{"day":"2026-12-09"}"#)
        // Name matches but the content is not a decodable draft: keep it.
        let corrupt = try write("MealPhotoReviews/\(digest(owned.owner + "\n2026-12-11")).json", contents: "not json")
        let foreign = try write("MealPhotoReviews/\(digest(other.owner + "\n" + day)).json", contents: #"{"day":"2026-12-09"}"#)

        let removed = try AthleteLocalDataErasure.erase(session: owned, supportRoot: root)

        XCTAssertEqual(Set(removed), Set([photo, text]))
        XCTAssertFalse(exists(photo))
        XCTAssertFalse(exists(text))
        XCTAssertTrue(exists(mismatched))
        XCTAssertTrue(exists(corrupt))
        XCTAssertTrue(exists(foreign))
    }

    @MainActor
    func testShoppingListClearsOnlyThisSessionAndKeepsGuestAndOtherAccounts() throws {
        let owned = try session(userID: 7)
        let other = try session(userID: 8)
        let store = ShoppingListStore(directory: root.appendingPathComponent("ShoppingLists", isDirectory: true))
        try store.update(for: nil) { try $0.add("Guest milk") }
        try store.update(for: other) { try $0.add("Other eggs") }
        try store.update(for: owned) { try $0.add("Owned oats") }

        let removed = try AthleteLocalDataErasure.erase(session: owned, supportRoot: root)

        XCTAssertEqual(removed, [root.appendingPathComponent("ShoppingLists/lists.json")])
        XCTAssertTrue(try store.load(for: owned).items.isEmpty)
        XCTAssertEqual(try store.load(for: nil).items.map(\.name), ["Guest milk"])
        XCTAssertEqual(try store.load(for: other).items.map(\.name), ["Other eggs"])
    }

    @MainActor
    func testAbsentDataIsSuccessAndCreatesNothing() throws {
        let owned = try session(userID: 7)

        XCTAssertEqual(try AthleteLocalDataErasure.erase(session: owned, supportRoot: root), [])
        XCTAssertEqual(try AthleteLocalDataErasure.erase(session: owned, supportRoot: root), [])
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: root.path).isEmpty)
    }

    @MainActor
    func testSecondEraseAfterRemovalIsSuccess() throws {
        let owned = try session(userID: 7)
        let file = try write("TechniqueJumps/\(digest(owned.owner))/clip.mov")

        XCTAssertEqual(try AthleteLocalDataErasure.erase(session: owned, supportRoot: root).count, 1)
        XCTAssertFalse(exists(file))
        XCTAssertEqual(try AthleteLocalDataErasure.erase(session: owned, supportRoot: root), [])
    }

    @MainActor
    func testRootIsolationLeavesOtherRootsUntouched() throws {
        let owned = try session(userID: 7)
        let otherRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("athlete-erasure-other-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: otherRoot) }
        let otherFile = otherRoot.appendingPathComponent("StrengthWorkouts/\(digest(owned.owner)).json")
        try FileManager.default.createDirectory(at: otherFile.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("{}".utf8).write(to: otherFile)
        try write("StrengthWorkouts/\(digest(owned.owner)).json")

        XCTAssertEqual(try AthleteLocalDataErasure.erase(session: owned, supportRoot: root).count, 1)
        XCTAssertTrue(exists(otherFile))
    }
}
