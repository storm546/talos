import CryptoKit
import Foundation
@testable import Talos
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

    @discardableResult
    private func write(_ relativePath: String) throws -> URL {
        let url = root.appendingPathComponent(relativePath)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("{}".utf8).write(to: url)
        return url
    }

    private func exists(_ url: URL) -> Bool {
        FileManager.default.fileExists(atPath: url.path)
    }

    @MainActor
    func testRemovesOnlyExactOwnerHashPaths() throws {
        let owner = "athlete-\(UUID().uuidString)"
        let other = "athlete-\(UUID().uuidString)"
        let mine = digest(owner)
        let theirs = digest(other)
        let guest = digest("guest")

        let ownFiles = try AthleteLocalDataErasure.fileNamespaces.map { try write("\($0)/\(mine).json") }
        let ownDirectories = try AthleteLocalDataErasure.directoryNamespaces.map { try write("\($0)/\(mine)/entry.bin") }
        let ownStarterPreferences = try write("StarterPreferences/\(digest("account\n" + owner)).json")

        let foreign = try AthleteLocalDataErasure.fileNamespaces.map { try write("\($0)/\(theirs).json") }
        let guestFile = try write("StrengthWorkouts/\(guest).json")
        // Bare-owner starter path is not the account-scoped key the store reads, so it is not this owner's file.
        let unscopedStarter = try write("StarterPreferences/\(mine).json")
        // Sibling names around the exact owner hash must not match.
        let siblings = [
            try write("StrengthWorkouts/\(mine).json.bak"),
            try write("StrengthWorkouts/\(mine)-copy.json"),
            try write("ShoppingLists/\(mine).json"),
        ]

        let removed = try AthleteLocalDataErasure.erase(owner: owner, supportRoot: root)

        XCTAssertEqual(removed.count, ownFiles.count + ownDirectories.count + 1)
        for url in ownFiles + ownDirectories + [ownStarterPreferences] {
            XCTAssertFalse(exists(url), url.path)
        }
        for url in foreign + siblings + [guestFile, unscopedStarter] {
            XCTAssertTrue(exists(url), url.path)
        }
    }

    @MainActor
    func testAbsentDataIsSuccessAndCreatesNothing() throws {
        let owner = "athlete-\(UUID().uuidString)"

        XCTAssertEqual(try AthleteLocalDataErasure.erase(owner: owner, supportRoot: root), [])
        XCTAssertEqual(try AthleteLocalDataErasure.erase(owner: owner, supportRoot: root), [])
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: root.path).isEmpty)
    }

    @MainActor
    func testSecondEraseAfterRemovalIsSuccess() throws {
        let owner = "athlete-\(UUID().uuidString)"
        let file = try write("TechniqueJumps/\(digest(owner))/clip.mov")

        XCTAssertEqual(try AthleteLocalDataErasure.erase(owner: owner, supportRoot: root).count, 1)
        XCTAssertFalse(exists(file))
        XCTAssertEqual(try AthleteLocalDataErasure.erase(owner: owner, supportRoot: root), [])
    }

    @MainActor
    func testEmptyOwnerIsRejectedWithoutTouchingDisk() throws {
        let guest = try write("StrengthWorkouts/\(digest("guest")).json")

        XCTAssertThrowsError(try AthleteLocalDataErasure.erase(owner: "", supportRoot: root)) { error in
            XCTAssertEqual(error as? AthleteLocalDataErasure.Failure, .emptyOwner)
        }
        XCTAssertTrue(exists(guest))
    }

    @MainActor
    func testRootIsolationLeavesOtherRootsUntouched() throws {
        let owner = "athlete-\(UUID().uuidString)"
        let otherRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("athlete-erasure-other-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: otherRoot) }
        let otherFile = otherRoot.appendingPathComponent("StrengthWorkouts/\(digest(owner)).json")
        try FileManager.default.createDirectory(at: otherFile.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("{}".utf8).write(to: otherFile)
        try write("StrengthWorkouts/\(digest(owner)).json")

        XCTAssertEqual(try AthleteLocalDataErasure.erase(owner: owner, supportRoot: root).count, 1)
        XCTAssertTrue(exists(otherFile))
    }
}
