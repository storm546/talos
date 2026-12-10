import Foundation
import XCTest
@testable import TalosCore

// XCTest invokes these async cases across an isolation boundary. The class adds no stored state.
final class FoodLogQueueTests: XCTestCase, @unchecked Sendable {
    @MainActor
    func testOfflineQueueReopensAndReplaysOriginalBytesOnlyForItsOwner() async throws {
        let directory = try scratchDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        let first = try session()
        let nextLogin = try session(token: "next")
        let sameIDOtherServer = try session(host: "other.example")
        let otherAthlete = try session(athlete: 6)
        let queue = queueIn(directory)
        let oats = try add("Oats", queue: queue, session: first)
        let bread = try add("Bread", queue: queue, session: first)
        let offline = await queue.flush(for: first) { entry, _ in
            XCTAssertEqual(entry.id, oats.id)
            throw URLError(.notConnectedToInternet)
        }
        XCTAssertEqual((offline.failure as? URLError)?.code, .notConnectedToInternet)

        let restored = queueIn(directory)
        XCTAssertEqual(try restored.entries(for: nextLogin).map(\.id), [oats.id, bread.id])
        XCTAssertTrue(try restored.entries(for: sameIDOtherServer).isEmpty)
        XCTAssertTrue(try restored.entries(for: otherAthlete).isEmpty)

        var sent: [Data] = []
        let receipt = await restored.flush(for: nextLogin) { entry, connection in
            XCTAssertEqual(connection.token, nextLogin.token)
            sent.append(entry.body)
        }
        XCTAssertNil(receipt.failure)
        XCTAssertEqual(sent, [oats.body, bread.body])
        XCTAssertEqual(receipt.outcomes, [oats.id: .saved, bread.id: .saved])
        XCTAssertEqual(restored.serverRevision(for: first), 2)
        XCTAssertTrue(try restored.entries(for: nextLogin).isEmpty)
    }

    @MainActor
    func testErasureDropsTheEntryAndPermanentFailureDoesNotBlockLaterEntries() async throws {
        let directory = try scratchDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let owner = try session()
        let queue = queueIn(directory)
        let stale = try add("Stale", queue: queue, session: owner)
        let rejected = try add("Rejected", queue: queue, session: owner)
        let fresh = try add("Fresh", queue: queue, session: owner)
        let report = await queue.flush(for: owner) { entry, _ in
            switch entry.id {
            case stale.id: throw ClubError.erasedClientID
            case rejected.id: throw ClubError.http(422)
            case fresh.id: break
            default: XCTFail("Unexpected submission")
            }
        }
        XCTAssertNil(report.failure)
        XCTAssertEqual(report.outcomes, [stale.id: .erased, rejected.id: .rejected(422), fresh.id: .saved])
        XCTAssertEqual(queue.serverRevision(for: owner), 2)

        let restored = queueIn(directory)
        let pending = try XCTUnwrap(try restored.entries(for: owner).first)
        XCTAssertEqual(pending.id, rejected.id)
        XCTAssertEqual(pending.rejection, 422)
        let nothing = await restored.flush(for: owner) { _, _ in XCTFail("Retried a terminal submission") }
        XCTAssertTrue(nothing.outcomes.isEmpty)
        try restored.discard(pending, for: owner)
        XCTAssertTrue(try restored.entries(for: owner).isEmpty)
    }

    @MainActor
    func testConsentFailureRetriesOnlyAfterExplicitApprovalWithOriginalBytes() async throws {
        let directory = try scratchDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let owner = try session()
        let queue = queueIn(directory)
        let entry = try add("Consent", queue: queue, session: owner)
        let rejected = await queue.flush(for: owner) { _, _ in throw ClubError.http(403) }
        XCTAssertEqual(rejected.outcomes[entry.id], .rejected(403))
        let restored = queueIn(directory)
        let automatic = await restored.flush(for: owner) { _, _ in XCTFail("Automatically retried 403") }
        XCTAssertTrue(automatic.outcomes.isEmpty)

        try restored.retryAfterConsent(entry, for: owner)
        let approved = await restored.flush(for: owner) { persisted, _ in
            XCTAssertEqual(persisted.id, entry.id)
            XCTAssertEqual(persisted.body, entry.body)
        }
        XCTAssertEqual(approved.outcomes[entry.id], .saved)
        XCTAssertTrue(try restored.entries(for: owner).isEmpty)
    }

    @MainActor
    func testLegacyPendingMigratesWithSameRequestIdentity() async throws {
        struct LegacyPending: Encodable {
            let write: NutritionDiary.FoodLogWrite
            let nameBg = "Овес"
            let nameEn = "Oats"
        }
        let directory = try scratchDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let owner = try session()
        let food = try JSONDecoder().decode(NutritionDiary.Food.self, from: Data(
            #"{"id":7,"kcal":290,"proteinG":10,"carbsG":56,"fatG":7}"#.utf8
        ))
        let prior = try XCTUnwrap(NutritionDiary.FoodLogWrite(day: "2026-12-09", meal: .lunch,
                                                            food: food, amount: 48, serving: nil))
        try JSONEncoder().encode(LegacyPending(write: prior)).write(to: file(for: owner, in: directory))
        let queue = queueIn(directory)
        let second = try add("Yogurt", queue: queue, session: owner)
        let restored = queueIn(directory)
        let pending = try restored.entries(for: owner)
        XCTAssertEqual(pending.map(\.id), [prior.submissionID, second.id])
        let first = try XCTUnwrap(pending.first)
        let payload = try XCTUnwrap(JSONSerialization.jsonObject(with: first.body) as? [String: Any])
        XCTAssertEqual(payload["client_id"] as? String, prior.submissionID)
        XCTAssertEqual(payload["food_id"] as? Int, 7)
        XCTAssertEqual(payload["grams"] as? Double, 48)
        XCTAssertEqual(first.nameBg, "Овес")
        let quick = try XCTUnwrap(JSONSerialization.jsonObject(with: second.body) as? [String: Any])
        XCTAssertEqual(quick["label"] as? String, "Yogurt")
        XCTAssertEqual(quick["protein_g"] as? Double, 5)
        XCTAssertNil(quick["grams"])
        XCTAssertNil(quick["food_id"])
    }

    @MainActor
    func testConcurrentDrainCannotResendOrDiscardInFlightEntry() async throws {
        let directory = try scratchDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let owner = try session()
        let queue = queueIn(directory)
        let first = try add("One", queue: queue, session: owner)
        let report = await queue.flush(for: owner) { pending, session in
            if pending.id == first.id {
                XCTAssertTrue(queue.isSending(for: session))
                XCTAssertThrowsError(try queue.discard(pending, for: session)) {
                    XCTAssertEqual($0 as? FoodLogQueue.QueueError, .sending)
                }
                let concurrent = await queue.flush(for: session) { _, _ in XCTFail("Sent twice") }
                XCTAssertTrue(concurrent.outcomes.isEmpty)
                _ = try self.add("Another", queue: queue, session: session)
            }
        }
        XCTAssertNil(report.failure)
        XCTAssertEqual(report.outcomes.count, 2)
        XCTAssertTrue(try queue.entries(for: owner).isEmpty)
    }

    @MainActor
    func testMealCopyKeepsOneReceiptAcrossRelaunchAndRejectsAnotherAthletesPreview() throws {
        let directory = try scratchDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let owner = try session()
        let copies: [NutritionDiary.Entry] = try JSONDecoder().decode([NutritionDiary.Entry].self, from: Data("""
        [{"id":9,"athleteId":5,"day":"2026-12-08","meal":"lunch","kcal":350},
         {"id":8,"athleteId":5,"day":"2026-12-08","meal":"lunch","kcal":160},
         {"id":7,"athleteId":5,"day":"2026-12-07","meal":"dinner","kcal":450}]
        """.utf8))
        let meals = NutritionDiary.RecentMeal.latest(in: copies, pageSize: 3)
        XCTAssertEqual(meals.map(\.meal), [.lunch])
        let lunch = try XCTUnwrap(meals.first)
        XCTAssertEqual(lunch.entries.map(\.id), [8, 9])
        XCTAssertThrowsError(try queueIn(directory).enqueueCopy(lunch, to: "2026-12-09", for: session(athlete: 6)))
        let entry = try queueIn(directory).enqueueCopy(lunch, to: "2026-12-09", for: owner)
        let restored = try queueIn(directory).enqueueCopy(lunch, to: "2026-12-09", for: owner)
        XCTAssertEqual(restored.id, entry.id)
        XCTAssertEqual(restored.body, entry.body)
        let payload = try XCTUnwrap(JSONSerialization.jsonObject(with: restored.body) as? [String: String])
        XCTAssertEqual(payload, ["from_day": "2026-12-08", "to_day": "2026-12-09", "from_meal": "lunch",
                                 "to_meal": "lunch", "client_id": entry.id])
    }

    private func session(host: String = "club.example", athlete: Int = 5, token: String = "test") throws -> ClubSession {
        try ClubSession(server: ClubAPI.serverURL("https://\(host)"),
                        user: ClubUser(id: athlete, name: "Fixture", role: "athlete", clubId: 1), token: token)
    }

    private func scratchDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
        return url
    }

    private func file(for session: ClubSession, in directory: URL) -> URL {
        directory.appendingPathComponent("\(session.server.host ?? "")-\(session.user.id).json")
    }

    @MainActor
    private func queueIn(_ directory: URL) -> FoodLogQueue {
        FoodLogQueue { self.file(for: $0, in: directory) }
    }

    @MainActor
    private func add(_ food: String, queue: FoodLogQueue, session: ClubSession) throws -> FoodLogQueue.Entry {
        try queue.enqueueQuick(day: "2026-12-09", meal: .breakfast, label: food, kcal: 120, protein: 5,
                               carbs: 10, fat: 4, for: session)
    }
}
