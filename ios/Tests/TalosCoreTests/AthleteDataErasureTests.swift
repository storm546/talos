import Foundation
import XCTest
@testable import TalosCore

final class AthleteDataErasureTests: XCTestCase {
    private let session = ClubSession(server: URL(string: "https://club.example")!,
                                      user: ClubUser(id: 5, name: "Ana", role: "athlete", clubId: 2), token: "t")

    func testRejectsOtherServerBeforeAnyRequest() async {
        let api = ClubAPI(server: URL(string: "https://other.example")!)
        do { try await api.eraseAthleteData(session: session); XCTFail("expected throw") }
        catch { XCTAssertEqual(error as? ClubError, .invalidResponse) }
    }

    func testRejectsNonAthleteBeforeAnyRequest() async {
        let api = ClubAPI(server: session.server)
        let coach = ClubSession(server: session.server, user: ClubUser(id: 5, name: "Ana", role: "coach", clubId: 2), token: "t")
        do { try await api.eraseAthleteData(session: coach); XCTFail("expected throw") }
        catch { XCTAssertEqual(error as? ClubError, .invalidResponse) }
    }
}
