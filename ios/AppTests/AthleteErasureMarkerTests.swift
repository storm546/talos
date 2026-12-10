import Foundation
@testable import Talos
import XCTest

final class AthleteErasureMarkerTests: XCTestCase {
    private func temporarySupportRoot() throws -> URL {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("athlete-erasure-marker-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }

    private func markerFiles(in root: URL) throws -> [URL] {
        let directory = root.appendingPathComponent("AthleteErasure", isDirectory: true)
        guard FileManager.default.fileExists(atPath: directory.path) else { return [] }
        return try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
    }

    func testMarkerPersistsUntilClearedAndClearIsIdempotent() throws {
        let root = try temporarySupportRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let owner = "https://club.example#42"

        XCTAssertFalse(try AthleteErasureMarker.contains(owner: owner, supportRoot: root))
        try AthleteErasureMarker.set(owner: owner, supportRoot: root)
        XCTAssertTrue(try AthleteErasureMarker.contains(owner: owner, supportRoot: root))
        XCTAssertEqual(try markerFiles(in: root).count, 1)

        // A repeated set keeps one marker rather than adding another.
        try AthleteErasureMarker.set(owner: owner, supportRoot: root)
        XCTAssertEqual(try markerFiles(in: root).count, 1)

        try AthleteErasureMarker.clear(owner: owner, supportRoot: root)
        XCTAssertFalse(try AthleteErasureMarker.contains(owner: owner, supportRoot: root))
        XCTAssertEqual(try markerFiles(in: root).count, 0)

        // Clearing a missing marker, including when the namespace directory is absent, is a no-op.
        XCTAssertNoThrow(try AthleteErasureMarker.clear(owner: owner, supportRoot: root))
        let empty = try temporarySupportRoot()
        defer { try? FileManager.default.removeItem(at: empty) }
        XCTAssertNoThrow(try AthleteErasureMarker.clear(owner: owner, supportRoot: empty))
        XCTAssertFalse(try AthleteErasureMarker.contains(owner: owner, supportRoot: empty))
    }

    func testMarkerIsEmptyAndHoldsNoTokenMaterial() throws {
        let root = try temporarySupportRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let owner = "https://club.example#7"

        try AthleteErasureMarker.set(owner: owner, supportRoot: root)
        let files = try markerFiles(in: root)
        XCTAssertEqual(files.count, 1)
        XCTAssertEqual(try Data(contentsOf: files[0]), Data())
        XCTAssertFalse(files[0].lastPathComponent.contains("club.example"))
        XCTAssertFalse(files[0].lastPathComponent.contains("#"))
    }

    func testMarkersAreIsolatedByServerAndAccount() throws {
        let root = try temporarySupportRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let first = "https://club.example#1"
        let sameAccountOtherServer = "https://other.example#1"
        let otherAccountSameServer = "https://club.example#2"
        let prefixLookalike = "https://club.example#11"

        try AthleteErasureMarker.set(owner: first, supportRoot: root)
        XCTAssertTrue(try AthleteErasureMarker.contains(owner: first, supportRoot: root))
        XCTAssertFalse(try AthleteErasureMarker.contains(owner: sameAccountOtherServer, supportRoot: root))
        XCTAssertFalse(try AthleteErasureMarker.contains(owner: otherAccountSameServer, supportRoot: root))
        XCTAssertFalse(try AthleteErasureMarker.contains(owner: prefixLookalike, supportRoot: root))

        try AthleteErasureMarker.set(owner: otherAccountSameServer, supportRoot: root)
        try AthleteErasureMarker.clear(owner: first, supportRoot: root)
        XCTAssertFalse(try AthleteErasureMarker.contains(owner: first, supportRoot: root))
        XCTAssertTrue(try AthleteErasureMarker.contains(owner: otherAccountSameServer, supportRoot: root))
        XCTAssertEqual(try markerFiles(in: root).count, 1)
    }
}
