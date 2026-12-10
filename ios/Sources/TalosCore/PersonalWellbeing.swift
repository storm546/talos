import Foundation

public struct PersonalWellbeing: Codable, Equatable, Sendable {
    public struct Rating: Codable, Equatable, Sendable {
        public let sleep: Int?
        public let energy: Int?
        public init?(sleep: Int?, energy: Int?) {
            guard sleep != nil || energy != nil,
                  [sleep, energy].compactMap({ $0 }).allSatisfy((1...5).contains) else { return nil }
            self.sleep = sleep
            self.energy = energy
        }
    }

    private var rows: [String: Rating] = [:]
    public init() {}

    public func entry(_ day: String) -> Rating? { rows[day] }

    public mutating func trim(to days: [String]) {
        let keep = Set(days)
        rows = rows.filter { keep.contains($0.key) && Rating(sleep: $0.value.sleep, energy: $0.value.energy) != nil }
    }

    public mutating func set(_ rating: Rating?, day: String, days: [String]) {
        trim(to: days)
        guard days.contains(day) else { return }
        rows[day] = rating
    }

    /// Newest local calendar day first, including days that cross a daylight-saving boundary.
    public static func days(at now: Date, zone: TimeZone = .current) -> [String] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let today = calendar.startOfDay(for: now)
        return (0..<42).compactMap { calendar.date(byAdding: .day, value: -$0, to: today) }
            .map { talosDay($0, timeZone: zone) }
    }

    public func weeklyEnergy(days: [String]) -> (average: Double, count: Int)? {
        let values = days.prefix(7).compactMap { rows[$0]?.energy }
        guard !values.isEmpty else { return nil }
        return (Double(values.reduce(0, +)) / Double(values.count), values.count)
    }

    private struct Pair {
        let age: Int
        let week: Date
        let weekday: Int
        let higher: Bool
        let energy: Int
    }

    private struct Contrast {
        let lower: [Int]
        let higher: [Int]
        var lowerMean: Double { Double(lower.reduce(0, +)) / Double(lower.count) }
        var higherMean: Double { Double(higher.reduce(0, +)) / Double(higher.count) }

        init(_ pairs: [Pair]) {
            lower = pairs.filter { !$0.higher }.map(\.energy)
            higher = pairs.filter(\.higher).map(\.energy)
        }

        func repeats(_ minimum: Int) -> Bool {
            lower.count >= minimum && higher.count >= minimum && higherMean - lowerMean >= 1
        }

        // Use four estimated standard errors as a conservative guard for noisy self-ratings.
        var aboveNoise: Bool {
            guard repeats(4) else { return false }
            func varianceOfMean(_ values: [Int]) -> Double {
                let n = values.count
                let sum = values.reduce(0, +)
                let sumSquares = values.reduce(0) { $0 + $1 * $1 }
                return Double(n * sumSquares - sum * sum) / Double(n * n * (n - 1))
            }
            let spread = sqrt(varianceOfMean(lower) + varianceOfMean(higher))
            return higherMean - lowerMean > 4 * spread
        }
    }

    /// The newest local calendar date comes first. Compare only recorded sleep and energy from the same day.
    public func sleepEnergyPattern(days: [String]) -> (lower: Int, higher: Int, lowerMean: Double, higherMean: Double)? {
        // Parse the civil date labels in UTC so their differences count calendar days across DST.
        let format = Date.ISO8601FormatStyle(timeZone: .gmt).year().month().day().dateSeparator(.dash)
        guard let first = days.first, let today = try? format.parse(first) else { return nil }
        var calendar = Calendar(identifier: .iso8601)
        calendar.timeZone = .gmt
        let pairs = Set(days.prefix(42)).compactMap { day -> Pair? in
            guard let row = rows[day], let sleep = row.sleep, let energy = row.energy,
                  (1...5).contains(sleep), sleep != 3, (1...5).contains(energy),
                  let date = try? format.parse(day) else { return nil }
            let age = Int(today.timeIntervalSince(date) / 86_400)
            guard (0..<42).contains(age) else { return nil }
            let weekday = (calendar.component(.weekday, from: date) + 5) % 7
            let monday = date.addingTimeInterval(-Double(weekday) * 86_400)
            return Pair(age: age, week: monday, weekday: weekday, higher: sleep >= 4, energy: energy)
        }
        let ages = pairs.map(\.age)
        guard let oldest = ages.max(), let newest = ages.min(), oldest - newest >= 21,
              Contrast(pairs.filter { $0.age < 21 }).repeats(2),
              Contrast(pairs.filter { $0.age >= 21 }).repeats(2) else { return nil }
        let all = Contrast(pairs)
        guard all.aboveNoise else { return nil }
        // A weekend schedule or a changing baseline can separate the means without
        // a repeated contrast between like days in the same weeks.
        let repeated = Dictionary(grouping: pairs) { $0.weekday >= 5 }.values.contains { sameType in
            Contrast(sameType).aboveNoise &&
                Dictionary(grouping: sameType, by: \.weekday).values.contains { Contrast($0).repeats(2) } &&
                Dictionary(grouping: sameType, by: \.week).values.filter { Contrast($0).repeats(1) }.count >= 3
        }
        guard repeated else { return nil }
        return (all.lower.count, all.higher.count, all.lowerMean, all.higherMean)
    }

    public func patternCounts(days: [String]) -> (lower: Int, higher: Int)? {
        sleepEnergyPattern(days: days).map { ($0.lower, $0.higher) }
    }
}
