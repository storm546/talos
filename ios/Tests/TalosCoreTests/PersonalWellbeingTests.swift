import Foundation
import XCTest
@testable import TalosCore

final class PersonalWellbeingTests: XCTestCase {
    // All synthetic dates start on Monday. Formatting each civil date once keeps rolling tests inexpensive.
    private let start = Date(timeIntervalSince1970: 1_767_571_200) // 2026-01-05, UTC

    private func labels(_ count: Int) -> [String] {
        (0..<count).map { talosDay(start.addingTimeInterval(Double($0) * 86_400), timeZone: .gmt) }
    }

    func testMissingRatingsEditsAndRetention() throws {
        let dates = PersonalWellbeing.days(at: start, zone: .gmt)
        XCTAssertEqual(Set(dates).count, 42)
        var journal = PersonalWellbeing()
        XCTAssertNil(journal.weeklyEnergy(days: dates))
        XCTAssertNil(journal.sleepEnergyPattern(days: dates))
        XCTAssertNil(PersonalWellbeing.Rating(sleep: 0, energy: 1))
        XCTAssertNil(PersonalWellbeing.Rating(sleep: nil, energy: nil))
        journal.set(.init(sleep: 4, energy: nil), day: dates[3], days: dates)
        XCTAssertNil(journal.weeklyEnergy(days: dates))
        for (index, energy) in [(0, 4), (6, 2), (7, 5)] {
            journal.set(.init(sleep: nil, energy: energy), day: dates[index], days: dates)
        }
        XCTAssertEqual(journal.weeklyEnergy(days: dates)?.average, 3)
        XCTAssertEqual(journal.weeklyEnergy(days: dates)?.count, 2)
        journal.set(nil, day: dates[0], days: dates)
        XCTAssertEqual(journal.weeklyEnergy(days: dates)?.count, 1)
        let bytes = try JSONEncoder().encode(journal)
        XCTAssertEqual(try JSONDecoder().decode(PersonalWellbeing.self, from: bytes), journal)
        journal.trim(to: Array(dates.prefix(7)))
        XCTAssertNil(journal.entry(dates[7]))
    }

    func testSameDayMeansRequireRepeatedComparableWeeks() throws {
        let history = labels(84)
        XCTAssertEqual(history[0], "2026-01-05")
        let days = Array(history.prefix(42).reversed())
        func journal(_ values: (Int) -> (Int?, Int?)) -> PersonalWellbeing {
            var result = PersonalWellbeing()
            for (index, day) in history.prefix(42).enumerated() {
                let (sleep, energy) = values(index)
                result.set(.init(sleep: sleep, energy: energy), day: day, days: days)
            }
            return result
        }
        // Rotate high and low sleep across the same weekdays instead of encoding a weekly schedule.
        func slot(_ index: Int) -> Int {
            let weekday = index % 7
            guard index / 7 % 2 == 1 else { return weekday }
            return [1, 0, 3, 2, 4, 5, 6][weekday]
        }
        func linked(_ index: Int) -> (Int?, Int?) {
            switch slot(index) {
            case 0, 2: return (2, 1)
            case 1: return (4, 3)
            case 3: return (5, 5)
            default: return (3, 2)
            }
        }
        let real = journal(linked)
        let observed = try XCTUnwrap(real.sleepEnergyPattern(days: days))
        XCTAssertEqual(observed.lower, 12)
        XCTAssertEqual(observed.higher, 12)
        XCTAssertEqual(observed.lowerMean, 1)
        XCTAssertEqual(observed.higherMean, 4)
        XCTAssertEqual(real.patternCounts(days: days)?.lower, observed.lower)
        XCTAssertNil(real.sleepEnergyPattern(days: Array(days.prefix(21))))
        XCTAssertNil(real.sleepEnergyPattern(days: Array(history.suffix(42).reversed())))
        let missing = journal { i in
            let (sleep, energy) = linked(i)
            return sleep == 2 ? (sleep, nil) : (nil, energy)
        }
        XCTAssertNil(missing.sleepEnergyPattern(days: days))
        let weekends = journal { $0 % 7 >= 5 ? (5, 5) : (1, 1) }
        XCTAssertNil(weekends.sleepEnergyPattern(days: days))
        let weekendOnly = journal { i in
            switch i % 7 {
            case 5: return (1, 1)
            case 6: return (5, 5)
            default: return (nil, nil)
            }
        }
        XCTAssertNil(weekendOnly.sleepEnergyPattern(days: days))
        let bursts = journal { [1, 4].contains($0 / 7) ? linked($0) : (nil, nil) }
        XCTAssertNil(bursts.sleepEnergyPattern(days: days))
        let noisy = journal {
            switch slot($0) {
            case 0: return (2, 1)
            case 1: return (4, 5)
            case 2: return (2, 5)
            case 3: return (4, 3)
            default: return (nil, nil)
            }
        }
        XCTAssertNil(noisy.sleepEnergyPattern(days: days))
    }

    func testFourMonthsOfDailyLooks() {
        let population = 96
        let history = labels(120)
        let windows = history.indices.map { Array(history[max(0, $0 - 41)...$0].reversed()) }
        var ever = [0, 0]
        var flaggedWindows = [0, 0]
        // Fixed evaluation seed. Both native suites use the same generator, histories and daily missingness.
        for person in 0..<population {
            var state = 318211 + person * 1009
            func draw(_ bound: Int) -> Int {
                state = state * 48271 % 2147483647
                return state % bound
            }
            var sleepBase = 3, energyBase = 3
            var diaries = [PersonalWellbeing(), PersonalWellbeing()]
            var flagged = [false, false]
            for (i, date) in history.enumerated() {
                let weekend = i % 7 >= 5
                // Independent, persistent ratings with a shared weekend lift in the null case.
                if draw(100) >= 35 { sleepBase = 1 + draw(5) }
                if draw(100) >= 45 { energyBase = 1 + draw(5) }
                let sleep = min(5, sleepBase + (weekend ? 1 : 0))
                let independent = min(5, energyBase + (weekend ? 1 : 0))
                let linked = max(1, min(5, sleep + draw(3) - 1))
                let logs = draw(100) >= (weekend ? 15 : 25)
                let sleepRated = draw(100) >= 10
                let energyRated = draw(100) >= 15
                for (index, energy) in [independent, linked].enumerated() {
                    if logs {
                        diaries[index].set(.init(sleep: sleepRated ? sleep : nil, energy: energyRated ? energy : nil),
                                          day: date, days: windows[i])
                    }
                    if diaries[index].sleepEnergyPattern(days: windows[i]) != nil {
                        flagged[index] = true
                        flaggedWindows[index] += 1
                    }
                }
            }
            for i in flagged.indices where flagged[i] { ever[i] += 1 }
        }
        print("Phone sleep/energy, seed 318211, \(population) people, 120 daily looks: independent \(ever[0]) people / \(flaggedWindows[0]) windows; linked \(ever[1]) people / \(flaggedWindows[1]) windows.")
        XCTAssertLessThanOrEqual(ever[0], 4)
        XCTAssertGreaterThanOrEqual(ever[1], 72)
    }
}
