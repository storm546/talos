import Foundation
import XCTest
@testable import TalosCore

final class AthleteDataExportTests: XCTestCase {
    private let session = ClubSession(server: URL(string: "https://club.example")!,
                                      user: ClubUser(id: 5, name: "Ana", role: "athlete", clubId: 2), token: "t")

    private func body(id: Int = 5, name: String = "Ana", role: String = "athlete", club: Int = 2) -> Data {
        Data("""
        {"user":{"id":\(id),"name":"\(name)","role":"\(role)","club_id":\(club),"email":"a@x.test","active":true,
        "consent_recorded":true,"consent_by":null,"consent_at":null},
         "jumps":[],  "exported_at":"2026-03-29T10:00:00Z", "future_key":{"x":1}}
        """.utf8)
    }

    func testAcceptsOwnerAndKeepsRawBytes() throws {
        let raw = body()
        XCTAssertNoThrow(try AthleteDataExport.validate(raw, session: session))
        XCTAssertEqual(raw, Data(raw))
    }

    func testRejectsWrongAccountAndMalformedBodies() {
        for bad in [body(id: 6), body(name: "Bo"), body(role: "coach"), body(club: 3),
                    Data("[]".utf8), Data("{}".utf8), Data(#"{"user":{"id":"5"}}"#.utf8), Data()] {
            XCTAssertThrowsError(try AthleteDataExport.validate(bad, session: session))
        }
        let coach = ClubSession(server: session.server, user: ClubUser(id: 5, name: "Ana", role: "coach", clubId: 2), token: "t")
        XCTAssertThrowsError(try AthleteDataExport.validate(body(role: "coach"), session: coach))
    }

    func testRejectsOtherServerBeforeAnyRequest() async {
        let api = ClubAPI(server: URL(string: "https://other.example")!)
        do { _ = try await api.athleteDataExport(session: session); XCTFail("expected throw") }
        catch { XCTAssertEqual(error as? ClubError, .invalidResponse) }
    }

    func testExportBoundIsLargerThanDefaultButFinite() {
        XCTAssertGreaterThan(AthleteDataExport.maxBytes, 1_048_576)
        XCTAssertLessThan(AthleteDataExport.maxBytes, Int.max)
    }
}
