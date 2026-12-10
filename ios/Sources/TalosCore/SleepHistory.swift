import Foundation

public struct SleepHistory: Equatable, Sendable {
    public struct Night: Identifiable, Equatable, Sendable {
        public let id: String
        public let day: String
        public let bedtime: String
        public let wakeTime: String
        public let minutes: Int
    }

    public let nights: [Night]
    public let recentAverageMinutes: Int?
    public let referenceAverageMinutes: Int?
    public let recentCount: Int
    public let referenceCount: Int
    public let recentDays: [String]

    struct Row: Decodable {
        let day: String
        let athleteId: Int?
        let bedtime: String?
        let wakeTime: String?
    }

    // "HH:mm" only, so a stray seconds or 24:00 value is never counted as a night.
    static func minuteOfDay(_ time: String?) -> Int? {
        guard let time, time.utf8.count == 5, time.dropFirst(2).first == ":",
              let hour = Int(time.prefix(2)), let minute = Int(time.suffix(2)),
              time.allSatisfy({ $0 == ":" || $0.isASCII && $0.isNumber }),
              (0..<24).contains(hour), (0..<60).contains(minute) else { return nil }
        return hour * 60 + minute
    }

    // A wake time at or before bedtime means the night crossed midnight.
    static func duration(bedtime: String?, wakeTime: String?) -> Int? {
        guard let start = minuteOfDay(bedtime), let end = minuteOfDay(wakeTime) else { return nil }
        return (end - start + 1440) % 1440
    }

    fileprivate static func shift(_ end: Date, _ days: Int) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return talosDay(calendar.date(byAdding: .day, value: days, to: end) ?? end, timeZone: .gmt)
    }

    fileprivate static func average(_ values: [Int]) -> Int? {
        values.isEmpty ? nil : Int((Double(values.reduce(0, +)) / Double(values.count)).rounded())
    }

    init(rows: [Row], through day: String, athlete: Int) throws {
        guard athlete > 0, let end = AthleteWeightHistory.date(day) else { throw ClubError.invalidResponse }
        func shifted(_ offset: Int) -> String { Self.shift(end, offset) }
        let first = shifted(-34), recentFirst = shifted(-6)
        guard Set(rows.map(\.day)).count == rows.count,
              rows.allSatisfy({ (first...day).contains($0.day) && AthleteWeightHistory.date($0.day) != nil &&
                  ($0.athleteId ?? athlete) == athlete }) else { throw ClubError.invalidResponse }
        nights = rows.compactMap { row in
            Self.duration(bedtime: row.bedtime, wakeTime: row.wakeTime).map {
                Night(id: row.day, day: row.day, bedtime: row.bedtime ?? "", wakeTime: row.wakeTime ?? "", minutes: $0)
            }
        }.sorted { $0.day < $1.day }
        let recent = nights.filter { $0.day >= recentFirst }.map(\.minutes)
        let reference = nights.filter { $0.day < recentFirst }.map(\.minutes)
        recentAverageMinutes = Self.average(recent)
        referenceAverageMinutes = Self.average(reference)
        recentCount = recent.count
        referenceCount = reference.count
        recentDays = (0..<7).map { shifted(-$0) }
    }
}

public extension ClubAPI {
    func sleepHistory(through day: String, session: ClubSession) async throws -> SleepHistory {
        guard session.server == server, session.user.id > 0, session.user.role == "athlete",
              let end = AthleteWeightHistory.date(day) else { throw ClubError.invalidResponse }
        let rows: [SleepHistory.Row] = try await request("/api/checkins", token: session.token, query: [
            URLQueryItem(name: "athlete_id", value: String(session.user.id)),
            URLQueryItem(name: "from", value: SleepHistory.shift(end, -34)), URLQueryItem(name: "to", value: day)])
        return try SleepHistory(rows: rows, through: day, athlete: session.user.id)
    }
}
