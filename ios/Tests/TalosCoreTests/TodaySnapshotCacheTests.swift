import Foundation
import XCTest
@testable import TalosCore

final class TodaySnapshotCacheTests: XCTestCase {
    @MainActor
    func testSnapshotRestoresOnlyExactOwnerDayAndLanguage() async throws {
        let key = "TodaySnapshotCacheTests.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: key))
        defer { defaults.removePersistentDomain(forName: key) }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(key)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let path = directory.appendingPathComponent("snapshot.json")
        let athlete = try session()
        let cache = TodaySnapshotCache(defaults: defaults) { path }
        cache.beginSession(athlete, restored: true)

        let expected = try scope(athlete)
        let result = try TodaySnapshot(scope: expected, response: body())
        try cache.save(result, version: cache.version)
        let reopened = TodaySnapshotCache(defaults: defaults) { path }
        reopened.beginSession(athlete, restored: true)

        XCTAssertEqual(try reopened.load(expected)?.summary().findings.first?.title, "Ready")
        XCTAssertNil(reopened.load(try scope(athlete, day: "2026-12-10")))
        XCTAssertNil(reopened.load(try scope(athlete, language: "bg")))
        XCTAssertNil(reopened.load(try scope(session(id: 5))))
        XCTAssertNil(reopened.load(try scope(session(server: "https://other.example"))))
        let encoded = try JSONEncoder().encode(result)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        let content = try XCTUnwrap(Data(base64Encoded: XCTUnwrap(json["response"] as? String)))
        let storedBody = try XCTUnwrap(JSONSerialization.jsonObject(with: content) as? [String: Any])
        XCTAssertNil(storedBody["unrelated_profile"])
        XCTAssertFalse(String(decoding: encoded, as: UTF8.self).contains("session-token"))
    }

    @MainActor
    func testDayPlanCacheRestoresOnlyMatchingScopeAndRejectsLateWrites() async throws {
        let key = "TodaySnapshotCacheTests.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: key))
        defer { defaults.removePersistentDomain(forName: key) }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(key)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let path = directory.appendingPathComponent("snapshot.json")
        let athlete = try session()
        let expected = try scope(athlete)
        let plan = try JSONDecoder().decode(EffectiveDayPlan.self, from: Data("""
        {"day":"2026-12-09","mode":"rest","plans":[]}
        """.utf8))
        let cache = TodaySnapshotCache(defaults: defaults) { path }
        cache.beginSession(athlete)
        try cache.saveDayPlan(plan, for: expected, version: cache.version)
        let reopened = TodaySnapshotCache(defaults: defaults) { path }
        reopened.beginSession(athlete, restored: true)
        let oldVersion = reopened.version
        XCTAssertEqual(reopened.loadDayPlan(expected), plan)
        XCTAssertNil(reopened.loadDayPlan(try scope(athlete, day: "2026-12-10")))
        XCTAssertNil(reopened.loadDayPlan(try scope(athlete, language: "bg")))
        XCTAssertNil(reopened.loadDayPlan(try scope(session(id: 5))))
        XCTAssertNil(reopened.loadDayPlan(try scope(session(server: "https://other.example"))))
        reopened.invalidate(for: athlete)
        XCTAssertNil(reopened.loadDayPlan(expected))
        XCTAssertThrowsError(try reopened.saveDayPlan(plan, for: expected, version: oldVersion))
        try reopened.saveDayPlan(plan, for: expected, version: reopened.version)
        reopened.beginSession(nil)
        XCTAssertNil(reopened.loadDayPlan(expected))
        XCTAssertFalse(FileManager.default.fileExists(atPath: directory.appendingPathComponent("day-plan.json").path))
    }

    @MainActor
    func testInvalidationAndSignOutRejectAlreadyFetchedToday() async throws {
        let key = "TodaySnapshotCacheTests.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: key))
        defer { defaults.removePersistentDomain(forName: key) }
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(key)
        defer { try? FileManager.default.removeItem(at: file) }
        let athlete = try session()
        let expected = try scope(athlete)
        let cache = TodaySnapshotCache(defaults: defaults) { file }
        cache.beginSession(athlete, restored: true)
        let running = cache.version
        let result = try TodaySnapshot(scope: expected, response: body())
        try cache.save(result, version: running)
        cache.invalidate(for: try session(id: 5))
        XCTAssertNotNil(cache.load(expected))
        cache.invalidate(for: athlete)
        XCTAssertNil(cache.load(expected))
        XCTAssertThrowsError(try cache.save(result, version: running))
        try cache.save(result, version: cache.version)
        cache.beginSession(nil)
        cache.beginSession(athlete)
        XCTAssertNil(cache.load(expected))
    }

    func testMismatchedServerMetadataIsNotCacheable() throws {
        let expected = try scope(session())
        XCTAssertThrowsError(try TodaySnapshot(scope: expected, response: body(language: "bg")))
        XCTAssertThrowsError(try TodaySnapshot(scope: expected, response: body(day: "2026-12-10")))
        XCTAssertThrowsError(try TodaySnapshot(scope: expected, response: body(role: "coach")))
    }

    private func scope(_ athlete: ClubSession, day: String = "2026-12-09", language: String = "en") throws -> TodaySnapshot.Scope {
        try XCTUnwrap(TodaySnapshot.Scope(session: athlete, day: day, language: language))
    }

    private func session(id: Int = 4, server: String = "https://club.example") throws -> ClubSession {
        let data = Data(#"{"server":"\#(server)","token":"session-token","user":{"id":\#(id),"name":"Athlete","role":"athlete","clubId":1}}"#.utf8)
        return try JSONDecoder().decode(ClubSession.self, from: data)
    }

    private func body(day: String = "2026-12-09", language: String = "en", role: String = "athlete") -> Data {
        Data(#"{"day":"\#(day)","language":"\#(language)","role":"\#(role)","findings":[{"title":"Ready","text":"Local"}],"unrelated_profile":"Private"}"#.utf8)
    }
}
