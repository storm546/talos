import XCTest
@testable import TalosCore

final class StrengthCalculatorTests: XCTestCase {
    private let standard = Array(StrengthCalculators.plateSizes.dropLast())

    // These examples are also asserted by the Android GymMathTest.
    func testMinimumPlateCountAndNearestLoads() throws {
        let exact = try XCTUnwrap(StrengthCalculators.plateLoad(target: 100, bar: 20, available: standard))
        XCTAssertEqual(exact, .init(total: 100, plates: [25, 15], exact: true, above: 100))
        let heavy = try XCTUnwrap(StrengthCalculators.plateLoad(target: 165, bar: 20, available: standard))
        XCTAssertEqual(heavy.plates, [25, 25, 20, 2.5])
        let fraction = try XCTUnwrap(StrengthCalculators.plateLoad(target: 12.5, bar: 10, available: standard))
        XCTAssertEqual(fraction.plates, [1.25])
        let micro = try XCTUnwrap(StrengthCalculators.plateLoad(target: 21, bar: 20, available: [0.5, 0.25]))
        XCTAssertEqual(micro.plates, [0.5])
        let nonGreedy = try XCTUnwrap(StrengthCalculators.plateLoad(target: 60, bar: 20, available: [15, 10]))
        XCTAssertEqual(nonGreedy.plates, [10, 10])
        let odd = try XCTUnwrap(StrengthCalculators.plateLoad(target: 101, bar: 20, available: standard))
        XCTAssertEqual(odd, .init(total: 100, plates: [25, 15], exact: false, above: 102.5))
        let belowBar = try XCTUnwrap(StrengthCalculators.plateLoad(target: 15, bar: 20, available: standard))
        XCTAssertEqual(belowBar, .init(total: 20, plates: [], exact: false, above: 20))
        let empty = try XCTUnwrap(StrengthCalculators.plateLoad(target: 60, bar: 20, available: []))
        XCTAssertEqual(empty, .init(total: 20, plates: [], exact: false, above: nil))
        let twenties = try XCTUnwrap(StrengthCalculators.plateLoad(target: 70, bar: 20, available: [20]))
        XCTAssertEqual(twenties, .init(total: 60, plates: [20], exact: false, above: 100))
    }

    func testMaxEstimatesAndRoundedPercentages() throws {
        XCTAssertEqual(StrengthCalculators.epley(load: 100, reps: 1), 100)
        XCTAssertEqual(StrengthCalculators.brzycki(load: 100, reps: 1), 100)
        XCTAssertEqual(StrengthCalculators.epley(load: 100, reps: 5), 116.667, accuracy: 0.001)
        XCTAssertEqual(StrengthCalculators.brzycki(load: 100, reps: 5), 112.5)
        let brzycki = try XCTUnwrap(StrengthCalculators.brzycki(load: 80, reps: 10))
        XCTAssertEqual(StrengthCalculators.epley(load: 80, reps: 10), brzycki, accuracy: 1e-9)
        XCTAssertNil(StrengthCalculators.brzycki(load: 50, reps: 37))
        let table = StrengthCalculators.percentages(oneRepMax: 133.3)
        XCTAssertEqual(table.count, 11)
        XCTAssertEqual(table.map(\.percent), [100, 95, 90, 85, 80, 75, 70, 65, 60, 55, 50])
        XCTAssertEqual(table.first?.load, 132.5)
        XCTAssertEqual(table[2].load, 117.5)
        XCTAssertEqual(table.last?.load, 65)
        XCTAssertEqual(StrengthCalculators.percentageTableReference(oneRepMax: 133.3), 133)
    }

    func testWarmupRoundingAndLightWork() {
        XCTAssertEqual(StrengthCalculators.warmup(working: 100, bar: 20), [
            .init(load: 20, reps: 10), .init(load: 40, reps: 5), .init(load: 60, reps: 3), .init(load: 80, reps: 2)
        ])
        XCTAssertEqual(StrengthCalculators.warmup(working: 30, bar: 20), [
            .init(load: 20, reps: 10), .init(load: 25, reps: 2)
        ])
        XCTAssertEqual(StrengthCalculators.warmup(working: 20, bar: 20), [])
        XCTAssertEqual(StrengthCalculators.warmup(working: 143, bar: 20), [
            .init(load: 20, reps: 10), .init(load: 57.5, reps: 5), .init(load: 85, reps: 3), .init(load: 115, reps: 2)
        ])
        XCTAssertEqual(StrengthCalculators.enteredLoad(" 12,5 "), 12.5)
        XCTAssertEqual(StrengthCalculators.enteredLoad("1000"), 1000)
        XCTAssertNil(StrengthCalculators.enteredLoad("1000,01"))
        XCTAssertNil(StrengthCalculators.enteredLoad("nan"))
    }
}
