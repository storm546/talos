import Foundation

public struct AthleteWeightHistory: Decodable, Sendable {
    public enum Period: Int, CaseIterable, Identifiable, Sendable {
        case week = 7, month = 30, quarter = 90

        public var id: Int { rawValue }
    }

    public struct Window: Hashable, Sendable {
        public let from: String
        public let through: String

        public init(through end: Date, period: Period, timeZone: TimeZone = .current) {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = timeZone
            let first = calendar.date(byAdding: .day, value: 1 - period.rawValue, to: calendar.startOfDay(for: end)) ?? end
            from = talosDay(first, timeZone: timeZone)
            through = talosDay(end, timeZone: timeZone)
        }

        fileprivate func contains(_ day: String) -> Bool { (from...through).contains(day) }
    }

    public struct Reading: Decodable, Identifiable, Sendable {
        public let day: String
        public let kg: Double
        public let trendKg: Double?

        public var id: String { day }
    }

    public struct Trend: Decodable, Identifiable, Sendable {
        public let day: String
        public let trendKg: Double

        public var id: String { day }
    }

    public let athleteId: Int
    public private(set) var weights: [Reading]
    public private(set) var trend: [Trend]

    public var knownWeights: [String: Double] {
        weights.reduce(into: [:]) { $0[$1.day] = $1.kg }
    }

    public static func date(_ day: String, timeZone: TimeZone = .gmt) -> Date? {
        guard day.utf8.count == 10,
              let date = try? Date.ISO8601FormatStyle(timeZone: timeZone).year().month().day().dateSeparator(.dash).parse(day),
              talosDay(date, timeZone: timeZone) == day else { return nil }
        return date
    }

    // The PUT route's limits are UTC diary day strings. Convert the oldest string to the athlete's local day.
    public static func editableDates(now: Date = .now, timeZone: TimeZone = .current) -> ClosedRange<Date> {
        let day = HealthWeightWrite.allowedDays(now: now).lowerBound
        return (date(day, timeZone: timeZone) ?? now)...now
    }

    func validated(window: Window, athlete: Int) throws -> AthleteWeightHistory {
        guard athleteId == athlete, Set(weights.map(\.day)).count == weights.count,
              Set(trend.map(\.day)).count == trend.count,
              weights.allSatisfy({ window.contains($0.day) && Self.date($0.day) != nil &&
                  (20...400).contains($0.kg) && $0.trendKg?.isFinite != false }),
              trend.allSatisfy({ window.contains($0.day) && Self.date($0.day) != nil && $0.trendKg.isFinite }) else {
            throw ClubError.invalidResponse
        }
        var result = self
        result.weights.sort { $0.day < $1.day }
        result.trend.sort { $0.day < $1.day }
        return result
    }
}

public extension ClubAPI {
    func athleteWeightHistory(_ window: AthleteWeightHistory.Window, session: ClubSession) async throws -> AthleteWeightHistory {
        guard session.server == server, session.user.id > 0, session.user.role == "athlete" else {
            throw ClubError.invalidResponse
        }
        let result: AthleteWeightHistory = try await request("/api/athletes/\(session.user.id)/weights", token: session.token,
            query: [URLQueryItem(name: "from", value: window.from), URLQueryItem(name: "to", value: window.through)])
        return try result.validated(window: window, athlete: session.user.id)
    }
}
