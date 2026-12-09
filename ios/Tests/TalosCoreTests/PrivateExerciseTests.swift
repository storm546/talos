import Foundation
@testable import TalosCore
import XCTest

final class PrivateExerciseTests: XCTestCase {
    private let session = ClubSession(server: URL(string: "https://club.example")!,
                                      user: ClubUser(id: 5, name: "A", role: "athlete", clubId: 2), token: "t")

    private func receipt(_ json: String) throws -> PrivateExercise.Receipt {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(PrivateExercise.Receipt.self, from: Data(json.utf8))
    }

    private let sample = PrivateExercise(name: " Лег преса ", nameEn: "Leg press", equipment: .machine,
                                         musclesPrimary: [.quads, .glutes], musclesSecondary: [.calves],
                                         cuesBg: ["Бавно"], cuesEn: [])

    private let goodReceipt = """
    {"id":9,"owner_id":5,"club_id":2,"name":"Лег преса","name_en":"Leg press","kind":"strength",
     "equipment":"machine","measure":"weight_reps","lower_body":true,"muscles_primary":["quads","glutes"],
     "muscles_secondary":["calves"],"cues_bg":["Бавно"],"cues_en":null,"owner_name":"A"}
    """

    func testBodyOmitsClubAndMatchesServerFields() throws {
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: sample.body()) as? [String: Any])
        XCTAssertNil(object["club_id"])
        XCTAssertNil(object["cues_en"])
        XCTAssertEqual(object["name"] as? String, "Лег преса")
        XCTAssertEqual(object["lower_body"] as? Bool, true)
        XCTAssertEqual(object["muscles_primary"] as? [String], ["quads", "glutes"])
        XCTAssertEqual(object["equipment"] as? String, "machine")
    }

    func testDefaultsAreUsableButNeedAName() throws {
        XCTAssertThrowsError(try PrivateExercise().body()) { XCTAssertEqual($0 as? PrivateExercise.ValidationError, .name) }
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: PrivateExercise(name: "Row").body()) as? [String: Any])
        XCTAssertEqual(object["kind"] as? String, "strength")
        XCTAssertEqual(object["measure"] as? String, "weight_reps")
        XCTAssertEqual(object["lower_body"] as? Bool, false)
    }

    func testLimitsAreRejectedBeforeWriting() {
        func error(_ exercise: PrivateExercise) -> PrivateExercise.ValidationError? {
            do { _ = try exercise.body(); return nil } catch { return error as? PrivateExercise.ValidationError }
        }
        XCTAssertEqual(error(PrivateExercise(name: String(repeating: "x", count: 101))), .name)
        XCTAssertEqual(error(PrivateExercise(name: "a", nameEn: String(repeating: "x", count: 101))), .nameEn)
        XCTAssertEqual(error(PrivateExercise(name: "a", musclesPrimary: Array(repeating: .chest, count: 21))), .muscles)
        XCTAssertEqual(error(PrivateExercise(name: "a", cuesEn: Array(repeating: "x", count: 5))), .cues)
        XCTAssertEqual(error(PrivateExercise(name: "a", cuesBg: [" "])), .cues)
        XCTAssertEqual(error(PrivateExercise(name: "a", cuesBg: [String(repeating: "x", count: 121)])), .cues)
    }

    func testReceiptMustMatchOwnerAndRequest() throws {
        XCTAssertTrue(sample.matches(try receipt(goodReceipt), session: session))
        XCTAssertFalse(sample.matches(try receipt(goodReceipt.replacingOccurrences(of: "\"owner_id\":5", with: "\"owner_id\":null")), session: session))
        XCTAssertFalse(sample.matches(try receipt(goodReceipt.replacingOccurrences(of: "\"owner_id\":5", with: "\"owner_id\":6")), session: session))
        XCTAssertFalse(sample.matches(try receipt(goodReceipt.replacingOccurrences(of: "\"id\":9", with: "\"id\":0")), session: session))
        XCTAssertFalse(sample.matches(try receipt(goodReceipt.replacingOccurrences(of: "\"kind\":\"strength\"", with: "\"kind\":\"mobility\"")), session: session))
    }

    func testCreatedRowKeepsPrivateOwnershipForCameraGating() throws {
        let row = try JSONDecoder().decode(TrainingExerciseName.self, from: Data("""
        {"id":9,"name":"Лег преса","nameEn":"Leg press","kind":"strength","ownerId":5}
        """.utf8))
        XCTAssertEqual(row.isSharedCatalogueExercise, false)
    }

    func testRejectsNonAthleteSession() async {
        let coach = ClubSession(server: session.server, user: ClubUser(id: 5, name: "C", role: "coach", clubId: 2), token: "t")
        do {
            _ = try await ClubAPI(server: session.server).createPrivateExercise(sample, session: coach)
            XCTFail("expected failure")
        } catch { XCTAssertEqual(error as? ClubError, .invalidResponse) }
    }
}
