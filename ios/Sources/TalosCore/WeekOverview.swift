import Foundation

public struct WeekRange: Hashable, Sendable {
    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .iso8601)
        calendar.timeZone = .gmt
        return calendar
    }()

    public let monday: Date
    public var sunday: Date { monday.addingTimeInterval(6 * 86_400) }
    public var firstDay: String { talosDay(monday, timeZone: .gmt) }
    public var lastDay: String { talosDay(sunday, timeZone: .gmt) }

    public var id: String {
        let year = Self.calendar.component(.yearForWeekOfYear, from: monday)
        let week = Self.calendar.component(.weekOfYear, from: monday)
        return String(format: "%04d-W%02d", year, week)
    }

    private init(monday: Date) { self.monday = monday }

    public init?(id: String) {
        let parts = id.split(separator: "-")
        guard id.utf8.count == 8, parts.count == 2, parts[1].first == "W",
              let year = Int(parts[0]), (1...9999).contains(year),
              let week = Int(parts[1].dropFirst()), (1...53).contains(week),
              let monday = Self.calendar.date(from: DateComponents(weekday: 2, weekOfYear: week, yearForWeekOfYear: year))
        else { return nil }
        self.init(monday: monday)
        guard self.id == id else { return nil }
    }

    public static func current(at now: Date = Date()) -> WeekRange {
        // Both club backends accept the current week in Sofia, regardless of the phone's time zone.
        var club = calendar
        club.timeZone = TimeZone(identifier: "Europe/Sofia") ?? .gmt
        var components = club.dateComponents([.yearForWeekOfYear, .weekOfYear], from: now)
        components.weekday = 2
        return WeekRange(monday: calendar.date(from: components) ?? calendar.startOfDay(for: now))
    }

    public func shifted(by weeks: Int) -> WeekRange {
        WeekRange(monday: monday.addingTimeInterval(Double(weeks) * 604_800))
    }

    public func contains(_ selection: WeekRange) -> Bool {
        (shifted(by: -52).monday...monday).contains(selection.monday)
    }
}

public struct WeekOverview: Decodable, Sendable {
    public struct Training: Decodable, Sendable {
        public struct Exercise: Decodable, Sendable {
            public let exercise: String?
            public let sets: Int
            public let volumeKg: Double
        }

        public let days: Int
        public let sessions: Int
        public let minutes: Int
        public let load: Double
        public let loadPreviousWeek: Double
        public let sets: Int
        public let volumeKg: Double
        public let topExercises: [Exercise]
    }

    public struct Checkins: Decodable, Sendable {
        public let days: Int
        public let wellbeingAvg: Double?
    }

    public struct Readiness: Decodable, Sendable {
        public let good: Int
        public let normal: Int
        public let takeCare: Int
        public let stillLearning: Int
    }

    public struct Nutrition: Decodable, Sendable {
        public let daysLogged: Int
        public let kcalAvg: Double?
        public let proteinAvg: Double?
        public let kcalTarget: Double?
        public let proteinTarget: Double?
    }

    public struct Weight: Decodable, Sendable {
        public let startTrend: Double?
        public let endTrend: Double?
    }

    public struct Record: Decodable, Sendable {
        public let measure: String
        public let value: Double
        public let unit: String
        public let reps: Int?
        public let exercise: String?
        public let nameBg: String?
        public let nameEn: String?
        public let previous: Previous?

        public struct Previous: Decodable, Sendable {
            public let value: Double?
            public let reps: Int?
        }
    }

    public struct Consistency: Decodable, Sendable {
        public struct Habit: Decodable, Sendable {
            public let percent: Int
            public let done: Int
            public let days: Int
        }

        public struct Streak: Decodable, Sendable {
            public let weeks: Int
            public let done: Int
            public let target: Int
        }

        public let checkin: Habit?
        public let training: Habit?
        public let streak: Streak?
    }

    public enum Summary: Equatable, Sendable {
        case ready(String), pending, absent
    }

    let week: String
    let from: String
    let to: String
    public let training: Training
    public let records: [Record]
    public let checkins: Checkins
    public let readiness: Readiness
    public let nutrition: Nutrition
    public let weight: Weight
    public let consistency: Consistency?
    private let text: String?
    private let phrasing: Bool?

    public var summary: Summary {
        if let text = text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty { return .ready(text) }
        return phrasing == true ? .pending : .absent
    }

    public var hasActivity: Bool {
        training.days > 0 || checkins.days > 0 || nutrition.daysLogged > 0 || !records.isEmpty || weight.endTrend != nil
    }

    func matches(_ range: WeekRange) -> Bool {
        week == range.id && from == range.firstDay && to == range.lastDay
    }
}

public extension ClubAPI {
    func weekOverview(_ range: WeekRange, language: String, session: ClubSession) async throws -> WeekOverview {
        guard session.server == server, session.user.role == "athlete", session.user.id > 0,
              language == "en" || language == "bg" else { throw ClubError.invalidResponse }
        let overview: WeekOverview = try await request("/api/me/week", token: session.token, query: [
            URLQueryItem(name: "week", value: range.id),
            URLQueryItem(name: "language", value: language)
        ])
        guard overview.matches(range) else { throw ClubError.invalidResponse }
        return overview
    }
}
