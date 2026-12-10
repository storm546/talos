import Foundation

public struct HealthSource: Codable, Hashable, Sendable {
    public let identifier: String
    public let name: String

    public init(identifier: String, name: String) {
        self.identifier = identifier
        self.name = name
    }

    public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.identifier == rhs.identifier
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(identifier)
    }
}

/// A nil selection uses Apple's normal aggregation. A saved publisher stays selected
/// even after it stops supplying samples or loses read access.
public enum HealthPublisherPreference {
    public static func key(owner: String?) -> String {
        owner.map { "health.publisher.account." + $0 } ?? "health.publisher.guest"
    }

    public static func selection(owner: String?, defaults: UserDefaults = .standard) -> HealthSource? {
        selection(from: defaults.data(forKey: key(owner: owner)))
    }

    public static func selection(from data: Data?) -> HealthSource? {
        guard let data else { return nil }
        return try? JSONDecoder().decode(HealthSource.self, from: data)
    }

    public static func save(_ selection: HealthSource?, owner: String?, defaults: UserDefaults = .standard) {
        let key = key(owner: owner)
        if let selection, let data = try? JSONEncoder().encode(selection) {
            defaults.set(data, forKey: key)
        } else {
            defaults.removeObject(forKey: key)
        }
    }

    public static func publishers(_ sources: [HealthSource]) -> [HealthSource] {
        let sorted = sources.sorted {
            let comparison = $0.name.localizedCaseInsensitiveCompare($1.name)
            if comparison != .orderedSame { return comparison == .orderedAscending }
            if $0.identifier != $1.identifier { return $0.identifier < $1.identifier }
            return $0.name < $1.name
        }
        var identifiers = Set<String>()
        return sorted.filter { identifiers.insert($0.identifier).inserted }
    }
}

public struct HealthReading<Value: Sendable>: Sendable {
    public let value: Value
    public let date: Date
    public let source: HealthSource

    public init(value: Value, date: Date, source: HealthSource) {
        self.value = value
        self.date = date
        self.source = source
    }
}

public struct HealthSleep: Sendable {
    public let period: DateInterval
    public let source: HealthSource

    public init(period: DateInterval, source: HealthSource) {
        self.period = period
        self.source = source
    }
}

public struct HealthWorkout: Identifiable, Sendable {
    public let id: UUID
    public let start: Date
    public let duration: TimeInterval
    public let end: Date
    public let source: HealthSource
    public let activity: UInt

    public init(id: UUID, start: Date, duration: TimeInterval, source: HealthSource, activity: UInt, end: Date? = nil) {
        self.id = id
        self.start = start
        self.duration = duration
        self.end = end ?? start.addingTimeInterval(duration)
        self.source = source
        self.activity = activity
    }
}

public struct HealthPreview: Sendable {
    public let restingHeartRate: HealthReading<Int>?
    public let estimatedRestingRate: Bool
    public let hrvSDNN: HealthReading<Double>?
    public let sleep: HealthSleep?
    public let weight: HealthReading<Double>?
    public let steps: Int?
    public let workouts: [HealthWorkout]

    public var hasReadings: Bool {
        restingHeartRate != nil || hrvSDNN != nil || sleep != nil || weight != nil || steps != nil
    }

    public var isEmpty: Bool { !hasReadings && workouts.isEmpty }

    /// Keep HealthKit SDNN as a distinct, display-only measure. Talos readiness expects RMSSD.
    public init(now: Date, calendar: Calendar, restingHeartRate: [HealthReading<Double>] = [],
                pulse: [HealthReading<Double>] = [], hrvSDNN: [HealthReading<Double>] = [],
                asleep: [HealthSleep] = [], weight: [HealthReading<Double>] = [],
                steps: Int? = nil, workouts: [HealthWorkout] = []) {
        let start = calendar.startOfDay(for: now)
        let yesterday = calendar.date(byAdding: .day, value: -1, to: start) ?? start
        let last24Hours = now.addingTimeInterval(-86_400)
        let sleep = Self.mainSleep(asleep, ending: start...now, startingAfter: yesterday)
        let resting = Self.latest(restingHeartRate, in: last24Hours...now)
        let estimate = resting == nil ? sleep.flatMap { Self.restingEstimate(pulse, during: $0) } : nil
        let rate = resting.flatMap { sample -> HealthReading<Int>? in
            let rounded = sample.value.rounded()
            guard (25...150).contains(rounded) else { return nil }
            return HealthReading(value: Int(rounded), date: sample.date, source: sample.source)
        }
        let bodyMass = Self.latest(weight, in: start...now).flatMap { sample -> HealthReading<Double>? in
            let rounded = (sample.value * 10).rounded() / 10
            guard (20...400).contains(rounded) else { return nil }
            return HealthReading(value: rounded, date: sample.date, source: sample.source)
        }
        self.restingHeartRate = rate ?? estimate
        self.estimatedRestingRate = estimate != nil
        self.hrvSDNN = Self.latest(hrvSDNN.filter { $0.value > 0 }, in: last24Hours...now)
        self.sleep = sleep
        self.weight = bodyMass
        self.steps = steps.flatMap { $0 >= 0 ? $0 : nil }
        self.workouts = workouts.filter {
            $0.start >= yesterday && $0.start < $0.end && $0.end <= now &&
                (60..<36_060).contains($0.duration)
        }.sorted { $0.start > $1.start }
    }

    private static func latest(_ samples: [HealthReading<Double>], in dates: ClosedRange<Date>) -> HealthReading<Double>? {
        samples.filter { dates.contains($0.date) && $0.value.isFinite }.max {
            if $0.date != $1.date { return $0.date < $1.date }
            return $0.source.identifier > $1.source.identifier
        }
    }

    /// Merge related stages by publisher. A short gap can contain an awake stage or an unrecorded stage.
    /// Keep separate naps and choose the longest episode ending on the athlete's local day.
    private static func mainSleep(_ samples: [HealthSleep], ending: ClosedRange<Date>, startingAfter: Date) -> HealthSleep? {
        var nights: [HealthSleep] = []
        let bySource = Dictionary(grouping: samples.filter {
            $0.period.duration > 0 && $0.period.start >= startingAfter && $0.period.end <= ending.upperBound
        }, by: \.source)
        for (_, group) in bySource {
            var current: HealthSleep?
            for sample in group.sorted(by: { $0.period.start < $1.period.start }) {
                if let previous = current, sample.period.start.timeIntervalSince(previous.period.end) <= 30 * 60 {
                    let end = max(previous.period.end, sample.period.end)
                    current = HealthSleep(period: DateInterval(start: previous.period.start, end: end), source: previous.source)
                } else {
                    if let current { nights.append(current) }
                    current = sample
                }
            }
            if let current { nights.append(current) }
        }
        return nights.filter { ending.contains($0.period.end) }.sorted {
            if $0.period.duration != $1.period.duration { return $0.period.duration > $1.period.duration }
            if $0.period.end != $1.period.end { return $0.period.end > $1.period.end }
            return $0.source.identifier < $1.source.identifier
        }.first
    }

    /// Same five-minute window, three-reading minimum and source preference as Android NightHeartRate.
    private static func restingEstimate(_ samples: [HealthReading<Double>], during sleep: HealthSleep) -> HealthReading<Int>? {
        let bySource = Dictionary(grouping: samples.filter {
            $0.date >= sleep.period.start && $0.date < sleep.period.end && $0.value > 0 && $0.value.isFinite
        }, by: \.source)

        let estimates = bySource.compactMap { source, samples -> (HealthReading<Double>, Int)? in
            let points = Dictionary(grouping: samples, by: \.date).values.compactMap { sameTime in
                Set(sameTime.map(\.value)).count == 1 ? sameTime.first : nil
            }.sorted { $0.date < $1.date }
            var end = 0
            var sum = 0.0
            var minimum = Double.infinity
            for (start, point) in points.enumerated() {
                while end < points.count && points[end].date.timeIntervalSince(point.date) < 300 {
                    sum += points[end].value
                    end += 1
                }
                if end - start >= 3 { minimum = min(minimum, sum / Double(end - start)) }
                sum -= point.value
            }
            guard minimum.isFinite else { return nil }
            return (HealthReading(value: minimum.rounded(), date: sleep.period.end, source: source), points.count)
        }
        let selected = estimates.min {
            let firstPreferred = $0.0.source == sleep.source
            let secondPreferred = $1.0.source == sleep.source
            if firstPreferred != secondPreferred { return firstPreferred }
            if $0.1 != $1.1 { return $0.1 > $1.1 }
            return $0.0.source.identifier < $1.0.source.identifier
        }?.0
        guard let selected, (25...150).contains(selected.value) else { return nil }
        return HealthReading(value: Int(selected.value), date: selected.date, source: selected.source)
    }
}
