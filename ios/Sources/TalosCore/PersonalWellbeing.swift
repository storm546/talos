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

    /// Require the same contrast in two consecutive three-week periods.
    public func patternCounts(days: [String]) -> (lower: Int, higher: Int)? {
        func counts(_ window: ArraySlice<String>) -> (Int, Int)? {
            var low: [Int] = [], high: [Int] = []
            for day in window {
                guard let row = rows[day], let sleep = row.sleep, let energy = row.energy else { continue }
                if sleep <= 2 { low.append(energy) }
                if sleep >= 4 { high.append(energy) }
            }
            guard low.count >= 2, high.count >= 2,
                  Double(high.reduce(0, +)) / Double(high.count) - Double(low.reduce(0, +)) / Double(low.count) >= 1
            else { return nil }
            return (low.count, high.count)
        }
        guard let a = counts(days.prefix(21)), let b = counts(days.dropFirst(21).prefix(21)) else { return nil }
        return (a.0 + b.0, a.1 + b.1)
    }
}
