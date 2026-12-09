import CryptoKit
import Foundation
@testable import Talos
import TalosCore
import XCTest

final class StarterPreferencesStoreTests: XCTestCase {
    @MainActor
    func testMigratesCamelCaseLegacyPreferencesIntoProtectedOwnerFile() throws {
        let owner = "starter-migration-test-\(UUID().uuidString)"
        let otherOwner = "starter-migration-test-\(UUID().uuidString)"
        let digest = SHA256.hash(data: Data(owner.utf8)).map { String(format: "%02x", $0) }.joined()
        let legacyKey = "starter.preferences." + digest
        let defaults = UserDefaults.standard
        defer {
            defaults.removeObject(forKey: legacyKey)
            XCTAssertTrue(StarterPreferencesStore.clear(owner: owner))
            XCTAssertTrue(StarterPreferencesStore.clear(owner: otherOwner))
        }

        let legacy = Data("""
        {"age":"older","movementPlan":true,"foodPlan":true,"simpleToday":true,
         "topics":["asthma"],"done":true}
        """.utf8)
        defaults.set(legacy, forKey: legacyKey)

        var expected = StarterPreferences()
        expected.age = .older
        expected.movementPlan = true
        expected.foodPlan = true
        expected.simpleToday = true
        expected.topics = [.asthma]
        expected.done = true

        XCTAssertEqual(StarterPreferencesStore.load(owner: owner), expected)
        XCTAssertNil(defaults.object(forKey: legacyKey))
        XCTAssertEqual(StarterPreferencesStore.load(owner: otherOwner), StarterPreferences())

        let file = try StrengthWorkoutStore.protectedFile(in: "StarterPreferences", owner: "account\n" + owner)
        let stored = try JSONDecoder().decode(StarterPreferences.self, from: Data(contentsOf: file))
        XCTAssertEqual(stored, expected)
        #if !targetEnvironment(simulator)
        let attributes = try FileManager.default.attributesOfItem(atPath: file.path)
        XCTAssertEqual(attributes[.protectionKey] as? FileProtectionType, .complete)
        #endif
    }
}
