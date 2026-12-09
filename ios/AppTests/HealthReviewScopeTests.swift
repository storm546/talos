import HealthKit
@testable import Talos
import XCTest

final class HealthReviewScopeTests: XCTestCase {
    @MainActor
    func testCheckInAndProfileAskForTheirOwnHealthKitTypes() {
        let reader = HealthKitReader()
        let checkIn: Set<HKObjectType> = [
            HKQuantityType(.restingHeartRate), HKQuantityType(.heartRate),
            HKQuantityType(.heartRateVariabilitySDNN), HKCategoryType(.sleepAnalysis)
        ]
        XCTAssertEqual(reader.readTypes(for: .checkIn), checkIn)
        XCTAssertEqual(reader.readTypes(for: .profile), checkIn.union([
            HKQuantityType(.bodyMass), HKQuantityType(.stepCount), HKObjectType.workoutType()
        ]))
    }
}
