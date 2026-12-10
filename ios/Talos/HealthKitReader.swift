import Foundation
import HealthKit
import SwiftUI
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

    func weightToday(now: Date = .now, calendar: Calendar = .current, publisherID: String? = nil) async throws -> HealthReading<Double>? {
        let sources = try await publisherSources(publisherID, for: [weight])
        guard sources?.isEmpty != true else { return nil }
        let readings = try await quantities(weight, unit: .gramUnit(with: .kilo), from: calendar.startOfDay(for: now), to: now, sources: sources)
        return HealthPreview(now: now, calendar: calendar, weight: readings).weight
    }

    func stepsToday(now: Date = Date(), calendar: Calendar = .current, publisherID: String? = nil) async throws -> Int? {
        let sources = try await publisherSources(publisherID, for: [steps])
        guard sources?.isEmpty != true else { return nil }
        return try await stepTotal(from: calendar.startOfDay(for: now), to: now, sources: sources)
    }

    func requestWorkoutAccess() async throws {
        try await store.requestAuthorization(toShare: [], read: [HKObjectType.workoutType()])
    }

    func recentWorkouts(now: Date = Date(), calendar: Calendar = .current, publisherID: String? = nil) async throws -> [HealthWorkout] {
        let today = calendar.startOfDay(for: now)
        let yesterday = calendar.date(byAdding: .day, value: -1, to: today) ?? today
        let sources = try await publisherSources(publisherID, for: [HKObjectType.workoutType()])
        guard sources?.isEmpty != true else { return [] }
        return try await workoutSamples(from: yesterday, to: now, sources: sources)
    }

    func readTypes(for scope: ReviewScope) -> Set<HKSampleType> {
        let checkInTypes: Set<HKSampleType> = [resting, pulse, hrv, sleep]
        switch scope {
        case .checkIn: return checkInTypes
        case .profile: return checkInTypes.union([weight, steps, HKObjectType.workoutType()])
        }
    }

    func requestReadAccess(for scope: ReviewScope) async throws {
        try await store.requestAuthorization(toShare: [], read: readTypes(for: scope))
    }

    func publishers(for scope: ReviewScope) async throws -> [HealthSource] {
        var result: [HealthSource] = []
        for type in readTypes(for: scope) {
            let sources = try await sources(for: type)
            result += sources.map { HealthSource(identifier: $0.bundleIdentifier, name: $0.name) }
        }
        return HealthPublisherPreference.publishers(result)
    }

    /// Nil preserves HealthKit's aggregate. An empty set means the saved
    /// publisher currently has no readable sources for these types.
    private func publisherSources(_ id: String?, for types: Set<HKSampleType>) async throws -> Set<HKSource>? {
        guard let id else { return nil }
        var matches = Set<HKSource>()
        for type in types {
            let available = try await sources(for: type)
            matches.formUnion(available.filter { $0.bundleIdentifier == id })
        }
        return matches
    }

    private func sources(for type: HKSampleType) async throws -> Set<HKSource> {
        try Task.checkCancellation()
        return try await withCheckedThrowingContinuation { continuation in
            let query = HKSourceQuery(sampleType: type, samplePredicate: nil) { _, sources, error in
                if let error = error as? HKError, error.code == .errorNoData {
                    continuation.resume(returning: [])
                } else if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume(returning: sources ?? [])
                }
            }
            store.execute(query)
        }
    }

    func read(_ scope: ReviewScope, now: Date = Date(), calendar: Calendar = .current, publisherID: String? = nil) async throws -> HealthPreview {
        let today = calendar.startOfDay(for: now)
        let yesterday = calendar.date(byAdding: .day, value: -1, to: today) ?? today
        let sources = try await publisherSources(publisherID, for: readTypes(for: scope))
        guard sources?.isEmpty != true else { return HealthPreview(now: now, calendar: calendar) }
        let last24Hours = now.addingTimeInterval(-86_400)
        let bpm = HKUnit.count().unitDivided(by: .minute())

        async let resting = quantities(self.resting, unit: bpm, from: last24Hours, to: now, sources: sources)
        async let hrv = quantities(self.hrv, unit: .secondUnit(with: .milli), from: last24Hours, to: now, sources: sources)
        async let sleep = sleepStages(from: yesterday, to: now, sources: sources)
        async let weight: [HealthReading<Double>] = scope == .profile
            ? quantities(self.weight, unit: .gramUnit(with: .kilo), from: today, to: now, sources: sources) : []
        async let steps: Int? = scope == .profile ? stepTotal(from: today, to: now, sources: sources) : nil
        async let workouts: [HealthWorkout] = scope == .profile ? workoutSamples(from: yesterday, to: now, sources: sources) : []

        let stages = try await sleep
        let restingSamples = try await resting
        let interval = HealthPreview(now: now, calendar: calendar, asleep: stages).sleep?.period
        let nightPulse: [HealthReading<Double>]
        if restingSamples.isEmpty, let interval {
            nightPulse = try await quantities(pulse, unit: bpm, from: interval.start, to: interval.end, sources: sources)
        } else {
            nightPulse = []
        }

        return try await HealthPreview(now: now, calendar: calendar, restingHeartRate: restingSamples,
                                       pulse: nightPulse, hrvSDNN: hrv, asleep: stages,
                                       weight: weight, steps: steps, workouts: workouts)
    }

    private func quantities(_ type: HKQuantityType, unit: HKUnit,
                            from start: Date, to end: Date, sources: Set<HKSource>?) async throws -> [HealthReading<Double>] {
        let predicate = HKSamplePredicate.quantitySample(type: type, predicate: dates(from: start, to: end, sources: sources))
        return try await samples(matching: predicate).map {
            HealthReading(value: $0.quantity.doubleValue(for: unit), date: $0.startDate, source: self.source(of: $0))
        }
    }

    private func sleepStages(from start: Date, to end: Date, sources: Set<HKSource>?) async throws -> [HealthSleep] {
        let predicate = HKSamplePredicate.categorySample(type: sleep, predicate: dates(from: start, to: end, sources: sources))
        return try await samples(matching: predicate).compactMap { sample in
            guard let stage = HKCategoryValueSleepAnalysis(rawValue: sample.value),
                  HKCategoryValueSleepAnalysis.allAsleepValues.contains(stage) else { return nil }
            return HealthSleep(period: DateInterval(start: sample.startDate, end: sample.endDate), source: self.source(of: sample))
        }
    }

    private func workoutSamples(from start: Date, to end: Date, sources: Set<HKSource>?) async throws -> [HealthWorkout] {
        let predicate = HKSamplePredicate.workout(dates(from: start, to: end, sources: sources))
        return try await samples(matching: predicate).map {
            HealthWorkout(id: $0.uuid, start: $0.startDate, duration: $0.duration, source: self.source(of: $0),
                          activity: $0.workoutActivityType.rawValue, end: $0.endDate)
        }
    }

    private func dates(from start: Date, to end: Date, sources: Set<HKSource>?) -> NSPredicate {
        let range = HKQuery.predicateForSamples(withStart: start, end: end, options: [.strictStartDate, .strictEndDate])
        guard let sources else { return range }
        return NSCompoundPredicate(andPredicateWithSubpredicates: [range, HKQuery.predicateForObjects(from: sources)])
    }

    private func samples<Sample: HKSample>(matching predicate: HKSamplePredicate<Sample>) async throws -> [Sample] {
        do {
            return try await HKSampleQueryDescriptor(predicates: [predicate], sortDescriptors: []).result(for: store)
        } catch let error as HKError where error.code == .errorNoData {
            return []
        }
    }

    private func stepTotal(from start: Date, to end: Date, sources: Set<HKSource>?) async throws -> Int? {
        let predicate = HKSamplePredicate.quantitySample(type: steps, predicate: dates(from: start, to: end, sources: sources))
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

/// Replaces pending reads and displayed HealthKit results when the active
/// publisher changes, including in another window.
struct HealthPublisherScope<Content: View>: View {
    @AppStorage private var preference: Data?
    private let content: (String?) -> Content

    init(owner: String?, @ViewBuilder content: @escaping (String?) -> Content) {
        _preference = AppStorage(HealthPublisherPreference.key(owner: owner))
        self.content = content
    }

    var body: some View {
        let publisherID = HealthPublisherPreference.selection(from: preference)?.identifier
        content(publisherID).id(publisherID)
    }
}
