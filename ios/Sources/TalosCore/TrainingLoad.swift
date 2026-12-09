import Foundation

public struct TrainingLoad: Decodable, Sendable {
    public struct Daily: Decodable, Identifiable, Sendable {
        public let day: String
        public let loggedLoad: Double?

        public var id: String { day }

        private enum CodingKeys: String, CodingKey { case day, load, loggedLoad, sessions }

        public init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            day = try values.decode(String.self, forKey: .day)
            if values.contains(.loggedLoad) {
                loggedLoad = try values.decodeIfPresent(Double.self, forKey: .loggedLoad)
            } else {
                let old = try values.decode(Double.self, forKey: .load)
                let sessions = try values.decode(Int.self, forKey: .sessions)
                loggedLoad = old != 0 || sessions > 0 ? old : nil
            }
        }
    }

    public struct Week: Decodable, Sendable {
        public let end: String
        public let load: Double
        public let monotony: Double?
        public let strain: Double?
    }

    public struct Usual: Decodable, Sendable { public let weeklyLoad: Double? }

    public struct Ratio: Decodable, Sendable {
        public let ready: Bool
        public let ratio: Double?
    }

    public let athleteId: Int
    public let day: String
    public let daily: [Daily]
    public let weeks: [Week]
    public let chronicLoad: Usual
    public let acuteChronic: Ratio

    public static func selectableDates(now: Date = .now, timeZone: TimeZone = .current) -> ClosedRange<Date> {
        // The API validates the diary dates against UTC. Represent those dates in the picker's local calendar.
        let formatter = Date.ISO8601FormatStyle(timeZone: timeZone).year().month().day().dateSeparator(.dash)
        let first = talosDay(now.addingTimeInterval(-730 * 86_400), timeZone: .gmt)
        let last = talosDay(now.addingTimeInterval(86_400), timeZone: .gmt)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let start = (try? formatter.parse(first)) ?? now
        let end = (try? formatter.parse(last)).flatMap {
            calendar.date(byAdding: .day, value: 1, to: $0)?.addingTimeInterval(-1)
        } ?? now
        return start...max(end, now)
    }

    public var loggedDays: Int { daily.filter { $0.loggedLoad != nil }.count }
    public var consecutiveDays: Int { daily.reversed().prefix { $0.loggedLoad != nil }.count }

    public var lastWeekLoad: Double? {
        let values = daily.suffix(7).compactMap(\.loggedLoad)
        return values.isEmpty ? nil : values.reduce(0, +)
    }

    public var latestCompleteWeek: Week? {
        guard daily.count >= 7, daily.suffix(7).allSatisfy({ $0.loggedLoad != nil }) else { return nil }
        return weeks.last(where: { $0.end == day })
    }

    public var usualWeeklyLoad: Double? { consecutiveDays >= 28 ? chronicLoad.weeklyLoad : nil }
    public var recentToUsualRatio: Double? { consecutiveDays >= 28 && acuteChronic.ready ? acuteChronic.ratio : nil }

    func matches(athleteId: Int, day: String) -> Bool {
        self.athleteId == athleteId && self.day == day && daily.count == 28 && daily.last?.day == day &&
            zip(daily, daily.dropFirst()).allSatisfy { $0.day < $1.day }
    }
}

public struct TrainingLoadSession: Decodable, Identifiable, Sendable {
    public let id: Int
    public let athleteId: Int
    public let day: String
    public let kind: String
    public let minutes: Int
    public let rpe: Int
    public let source: String
    public let load: Int
    public let clientId: String?
}

public extension ClubAPI {
    func athleteTrainingLoad(day: String, session: ClubSession) async throws -> TrainingLoad {
        guard session.server == server, session.user.role == "athlete", session.user.id > 0 else {
            throw ClubError.invalidResponse
        }
        let reply: TrainingLoad = try await request("/api/athletes/\(session.user.id)/load", token: session.token,
                                                    query: [URLQueryItem(name: "day", value: day),
                                                            URLQueryItem(name: "days", value: "28")])
        guard reply.matches(athleteId: session.user.id, day: day) else { throw ClubError.invalidResponse }
        return reply
    }

    func trainingLoadSessions(day: String, session: ClubSession) async throws -> [TrainingLoadSession] {
        guard session.server == server, session.user.role == "athlete", session.user.id > 0 else {
            throw ClubError.invalidResponse
        }
        let reply: [TrainingLoadSession] = try await request("/api/training-sessions", token: session.token,
                                                           query: [URLQueryItem(name: "from", value: day),
                                                                   URLQueryItem(name: "to", value: day)])
        guard reply.allSatisfy({ $0.athleteId == session.user.id && $0.day == day }) else {
            throw ClubError.invalidResponse
        }
        return reply
    }
}
