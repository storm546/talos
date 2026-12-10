import Foundation
import XCTest
@testable import TalosCore

final class PersonalWellbeingTests: XCTestCase {
    func testMissingRatingsEditsAndTwoIndependentWindows() throws {
        let dates = PersonalWellbeing.days(at: Date(timeIntervalSince1970: 1_798_000_000), zone: .gmt)
        XCTAssertEqual(Set(dates).count, 42)
        var journal = PersonalWellbeing()
        XCTAssertNil(PersonalWellbeing.Rating(sleep: 0, energy: 1))
        XCTAssertNil(PersonalWellbeing.Rating(sleep: nil, energy: nil))
        journal.set(.init(sleep: 4, energy: nil), day: dates[3], days: dates)
        XCTAssertNil(journal.weeklyEnergy(days: dates))
        for index in [0, 1, 21, 22] {
            journal.set(.init(sleep: 1, energy: 2), day: dates[index], days: dates)
        }
        for index in [2, 3, 23] {
            journal.set(.init(sleep: 4, energy: 4), day: dates[index], days: dates)
        }
        XCTAssertNil(journal.patternCounts(days: dates))
        journal.set(.init(sleep: 4, energy: 4), day: dates[24], days: dates)
        XCTAssertEqual(journal.patternCounts(days: dates)?.higher, 4)
        XCTAssertEqual(journal.weeklyEnergy(days: dates)?.average, 3)
        journal.set(.init(sleep: 4, energy: nil), day: dates[23], days: dates)
        XCTAssertNil(journal.patternCounts(days: dates))
        journal.set(nil, day: dates[0], days: dates)
        XCTAssertEqual(journal.weeklyEnergy(days: dates)?.count, 3)
        let bytes = try JSONEncoder().encode(journal)
        XCTAssertEqual(try JSONDecoder().decode(PersonalWellbeing.self, from: bytes), journal)
        journal.trim(to: Array(dates.prefix(7)))
        XCTAssertNil(journal.entry(dates[22]))
    }
}
