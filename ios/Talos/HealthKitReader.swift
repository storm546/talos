import Foundation
import HealthKit
import TalosCore

@MainActor
final class HealthKitReader {
    enum ReviewScope {
        case checkIn, profile
    }

    private let store = HKHealthStore()
#if TALOS_PERSONAL_TEAM_BETA
    // Personal Team builds have no HealthKit entitlement; treat HealthKit as unavailable.
    let isAvailable = false
#else
    let isAvailable = HKHealthStore.isHealthDataAvailable()
#endif

    private let resting = HKQuantityType(.restingHeartRate)
    private let pulse = HKQuantityType(.heartRate)
    private let hrv = HKQuantityType(.heartRateVariabilitySDNN)
    private let sleep = HKCategoryType(.sleepAnalysis)
    private let weight = HKQuantityType(.bodyMass)
    private let steps = HKQuantityType(.stepCount)

    func requestStepAccess() async throws {
        try await store.requestAuthorization(toShare: [], read: [steps])
    }

    func requestWeightAccess() async throws {
        try await store.requestAuthorization(toShare: [], read: [weight])
    }

    func weightToday(now: Date = .now, calendar: Calendar = .current) async throws -> HealthReading<Double>? {
        let readings = try await quantities(weight, unit: .gramUnit(with: .kilo), from: calendar.startOfDay(for: now), to: now)
        return HealthPreview(now: now, calendar: calendar, weight: readings).weight
    }

    func stepsToday(now: Date = Date(), calendar: Calendar = .current) async throws -> Int? {
        try await stepTotal(from: calendar.startOfDay(for: now), to: now)
    }

    func requestWorkoutAccess() async throws {
        try await store.requestAuthorization(toShare: [], read: [HKObjectType.workoutType()])
    }

    func recentWorkouts(now: Date = Date(), calendar: Calendar = .current) async throws -> [HealthWorkout] {
        let today = calendar.startOfDay(for: now)
        let yesterday = calendar.date(byAdding: .day, value: -1, to: today) ?? today
        return try await workoutSamples(from: yesterday, to: now)
    }

    func readTypes(for scope: ReviewScope) -> Set<HKObjectType> {
        let checkInTypes: Set<HKObjectType> = [resting, pulse, hrv, sleep]
        switch scope {
        case .checkIn: return checkInTypes
        case .profile: return checkInTypes.union([weight, steps, HKObjectType.workoutType()])
        }
    }

    func requestReadAccess(for scope: ReviewScope) async throws {
        try await store.requestAuthorization(toShare: [], read: readTypes(for: scope))
    }

    func read(_ scope: ReviewScope, now: Date = Date(), calendar: Calendar = .current) async throws -> HealthPreview {
        let today = calendar.startOfDay(for: now)
        let yesterday = calendar.date(byAdding: .day, value: -1, to: today) ?? today
        let last24Hours = now.addingTimeInterval(-86_400)
        let bpm = HKUnit.count().unitDivided(by: .minute())

        async let resting = quantities(self.resting, unit: bpm, from: last24Hours, to: now)
        async let hrv = quantities(self.hrv, unit: .secondUnit(with: .milli), from: last24Hours, to: now)
        async let sleep = sleepStages(from: yesterday, to: now)
        async let weight: [HealthReading<Double>] = scope == .profile
            ? quantities(self.weight, unit: .gramUnit(with: .kilo), from: today, to: now) : []
        async let steps: Int? = scope == .profile ? stepsToday(now: now, calendar: calendar) : nil
        async let workouts: [HealthWorkout] = scope == .profile ? recentWorkouts(now: now, calendar: calendar) : []

        let stages = try await sleep
        let restingSamples = try await resting
        let interval = HealthPreview(now: now, calendar: calendar, asleep: stages).sleep?.period
        let nightPulse: [HealthReading<Double>]
        if restingSamples.isEmpty, let interval {
            nightPulse = try await quantities(pulse, unit: bpm, from: interval.start, to: interval.end)
        } else {
            nightPulse = []
        }

        return try await HealthPreview(now: now, calendar: calendar, restingHeartRate: restingSamples,
                                       pulse: nightPulse, hrvSDNN: hrv, asleep: stages,
                                       weight: weight, steps: steps, workouts: workouts)
    }

    private func quantities(_ type: HKQuantityType, unit: HKUnit,
                            from start: Date, to end: Date) async throws -> [HealthReading<Double>] {
        let predicate = HKSamplePredicate.quantitySample(type: type, predicate: dates(from: start, to: end))
        return try await samples(matching: predicate).map {
            HealthReading(value: $0.quantity.doubleValue(for: unit), date: $0.startDate, source: source(of: $0))
        }
    }

    private func sleepStages(from start: Date, to end: Date) async throws -> [HealthSleep] {
        let predicate = HKSamplePredicate.categorySample(type: sleep, predicate: dates(from: start, to: end))
        return try await samples(matching: predicate).compactMap { sample in
            guard let stage = HKCategoryValueSleepAnalysis(rawValue: sample.value),
                  HKCategoryValueSleepAnalysis.allAsleepValues.contains(stage) else { return nil }
            return HealthSleep(period: DateInterval(start: sample.startDate, end: sample.endDate), source: source(of: sample))
        }
    }

    private func workoutSamples(from start: Date, to end: Date) async throws -> [HealthWorkout] {
        let predicate = HKSamplePredicate.workout(dates(from: start, to: end))
        return try await samples(matching: predicate).map {
            HealthWorkout(id: $0.uuid, start: $0.startDate, duration: $0.duration, source: source(of: $0),
                          activity: $0.workoutActivityType.rawValue, end: $0.endDate)
        }
    }

    private func dates(from start: Date, to end: Date) -> NSPredicate {
        HKQuery.predicateForSamples(withStart: start, end: end, options: [.strictStartDate, .strictEndDate])
    }

    private func samples<Sample: HKSample>(matching predicate: HKSamplePredicate<Sample>) async throws -> [Sample] {
        do {
            return try await HKSampleQueryDescriptor(predicates: [predicate], sortDescriptors: []).result(for: store)
        } catch let error as HKError where error.code == .errorNoData {
            return []
        }
    }

    private func stepTotal(from start: Date, to end: Date) async throws -> Int? {
        let predicate = HKSamplePredicate.quantitySample(type: steps, predicate: dates(from: start, to: end))
        let query = HKStatisticsQueryDescriptor(predicate: predicate, options: .cumulativeSum)
        do {
            let count = try await query.result(for: store)?.sumQuantity()?.doubleValue(for: .count()).rounded()
            return count.flatMap(Int.init(exactly:))
        } catch let error as HKError where error.code == .errorNoData {
            return nil
        }
    }

    private func source(of sample: HKSample) -> HealthSource {
        let revision = sample.sourceRevision
        let watch = revision.productType?.hasPrefix("Watch") == true || sample.device?.model == "Watch"
        let publisher = revision.source
        let name = watch && publisher.name != "Apple Watch" ? "\(publisher.name) · Apple Watch" : publisher.name
        return HealthSource(identifier: publisher.bundleIdentifier + (watch ? "#watch" : ""), name: name)
    }
}
