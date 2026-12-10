import Foundation
import TalosCore
@testable import Talos
import XCTest

final class PhoneWalkIntegrationTests: XCTestCase {
    @MainActor
    func testInstalledAppDeclaresMotionUsageAndClearsOnlySelectedOwnersWalk() throws {
        let purpose = try XCTUnwrap(Bundle.main.infoDictionary?["NSMotionUsageDescription"] as? String)
        XCTAssertFalse(purpose.isEmpty)
        let first = UUID().uuidString
        let second = UUID().uuidString
        func seed(_ owner: String) throws -> URL {
            struct Fixture: Encodable { let active: PhoneWalk }
            let url = try StrengthWorkoutStore.protectedFile(in: "PhoneWalk", owner: "account\n" + owner)
            let data = try JSONEncoder().encode(Fixture(active: PhoneWalk(start: .now)))
            try data.write(to: url, options: [.atomic, .completeFileProtection])
            return url
        }
        let firstFile = try seed(first)
        defer { try? FileManager.default.removeItem(at: firstFile) }
        let secondFile = try seed(second)
        defer { try? FileManager.default.removeItem(at: secondFile) }
        XCTAssertTrue(StarterPreferencesStore.clear(owner: first))
        XCTAssertFalse(FileManager.default.fileExists(atPath: firstFile.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: secondFile.path))
    }
}
