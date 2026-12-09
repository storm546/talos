import Foundation

public enum TodayPrimaryAction: Hashable, Sendable {
    case resumeWorkout, viewRest, choosePlan, startLighter, startPlan, checkIn, openWorkouts
}

public struct TodaySummary: Decodable, Sendable {
    public struct NextTest: Decodable, Sendable {
        public let id: Int
        public let title: String
        public let place: String
        public let test: String
        private let startsAt: String

        public var start: Date? {
            (try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(startsAt)) ??
                (try? Date.ISO8601FormatStyle().parse(startsAt))
        }
    }

    struct Plan: Decodable, Sendable {
        struct Item: Decodable, Sendable { let planId: Int }
        let items: [Item]
        let more: Int?
        let logged: Bool?
        let adjusted: String?
    }

    struct Adjustment: Decodable, Sendable {
        let mode: String?
    }
    public struct Readiness: Decodable, Sendable {
        public struct Factor: Decodable, Identifiable, Sendable {
            public struct Baseline: Decodable, Sendable {
                public let mean: Double?
                public let n: Int?
                public let needed: Int?
            }
            public struct Sleep: Decodable, Sendable { public let hours: Double? }

            public let adjustment: String?
            public let sleep: Sleep?
            public let key: String
            public let unit: String?
            public let value: Double?
            public let baseline: Baseline?
            public let state: String?

            public var id: String { key }

            public var displayedValue: Double? {
                guard let value else { return nil }
                let result = unit == "ln_ms" ? exp(value) : value
                return result.isFinite ? result : nil
            }

            private enum CodingKeys: String, CodingKey { case key, unit, value, baseline, state, sleep }

            public init(from decoder: Decoder) throws {
                let fields = try decoder.container(keyedBy: CodingKeys.self)
                key = try fields.decode(String.self, forKey: .key)
                unit = try fields.decodeIfPresent(String.self, forKey: .unit)
                baseline = try fields.decodeIfPresent(Baseline.self, forKey: .baseline)
                state = try fields.decodeIfPresent(String.self, forKey: .state)
                // The adjustment factor carries the athlete's optional text instead of a measurement.
                adjustment = key == "adjustment" ? try fields.decodeIfPresent(String.self, forKey: .value) : nil
                sleep = try fields.decodeIfPresent(Sleep.self, forKey: .sleep)
                value = key == "adjustment" ? nil : try fields.decodeIfPresent(Double.self, forKey: .value)
            }
        }
        public let status: String
        public let factors: [Factor]
    }

    public struct CheckIn: Decodable, Sendable {
        public let done: Bool
        public let wellbeing: Int?
        public let outOf: Int
    }

    public struct Nutrition: Decodable, Sendable {
        public struct Macros: Decodable, Sendable {
            public let kcal: Double?
            public let proteinG: Double?
        }
        public let eaten: Macros
        public let target: Macros?
        public let logs: Int
    }

    public struct Training: Decodable, Sendable {
        public let loggedLoad: Int?
        public let daily: [Int]

        private enum CodingKeys: String, CodingKey { case loggedLoad, daily, sessions, totalLoad }

        public init(from decoder: Decoder) throws {
            let fields = try decoder.container(keyedBy: CodingKeys.self)
            daily = try fields.decode([Int].self, forKey: .daily)
            if fields.contains(.loggedLoad) {
                loggedLoad = try fields.decodeIfPresent(Int.self, forKey: .loggedLoad)
            } else {
                // Older servers emitted zero total load even when the day had no sessions.
                let sessions = try? fields.nestedUnkeyedContainer(forKey: .sessions)
                loggedLoad = sessions?.isAtEnd == false ? try fields.decodeIfPresent(Int.self, forKey: .totalLoad) : nil
            }
        }
    }

    public struct Weight: Decodable, Sendable {
        public let kg: Double
        public let trendKg: Double?
    }

    public struct Finding: Decodable, Sendable {
        public let title: String
        public let text: String
        public let tone: String?
        public let card: String?
    }

    public struct Body: Decodable, Sendable {
        public let day: String
        public let pct: Double
        public let errorPct: Double?
    }

    public struct Form: Decodable, Sendable {
        public let exercise: String?
        public let day: String
        public let reps: Int?
        public let partial: Int?
        public let holdMs: Int?
        public let notes: Int
    }

    public struct Week: Decodable, Sendable {
        public let week: String
        public let consistency: WeekOverview.Consistency
    }

    public let day: String
    public let readiness: Readiness?
    public let checkin: CheckIn?
    let plan: Plan?
    let adjustment: Adjustment?
    public let nutrition: Nutrition?
    public let training: Training?
    public let weight: Weight?
    public let nextSession: NextTest?
    public let records: [WeekOverview.Record]?
    public let body: Body?
    public let form: Form?
    public let figure: TodayMuscleFigure?
    public let week: Week?
    public let unread: Int?
    public let findings: [Finding]

    public func primaryAction(hasDraft: Bool) -> TodayPrimaryAction {
        if hasDraft { return .resumeWorkout }
        let mode = adjustment?.mode ?? plan?.adjusted
        if mode == "rest" { return .viewRest }
        if let plan, plan.logged != true, !plan.items.isEmpty {
            if Set(plan.items.map(\.planId)).count > 1 || (plan.more ?? 0) > 0 { return .choosePlan }
            return mode == "lighter" ? .startLighter : .startPlan
        }
        return checkin?.done == true ? .openWorkouts : .checkIn
    }
}

public struct CheckInFields: Codable, Equatable, Sendable {
    public var sleep: Int?
    public var fatigue: Int?
    public var soreness: Int?
    public var stress: Int?
    public var mood: Int?
    public var trainingMinutes: Int?
    public var rpe: Int?
    public var restingHr: Int?
    public var hrvRmssd: Double?
    public var bedtime: String?
    public var wakeTime: String?

    public init() {}

    public var isValid: Bool {
        guard [sleep, fatigue, soreness, stress, mood].allSatisfy({ $0.map((1...5).contains) == true }),
              restingHr.map((25...150).contains) ?? true,
              hrvRmssd.map({ $0.isFinite && $0 > 0 && $0 <= 300 }) ?? true,
              (bedtime == nil) == (wakeTime == nil),
              (trainingMinutes == nil) == (rpe == nil),
              trainingMinutes.map((0...600).contains) ?? true, rpe.map((0...10).contains) ?? true else { return false }
        return [bedtime, wakeTime].compactMap { $0 }.allSatisfy {
            $0.utf8.count == 5 && $0.range(of: "^([01][0-9]|2[0-3]):[0-5][0-9]$", options: .regularExpression) != nil
        }
    }

    public func payload() throws -> Data {
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        return try encoder.encode(self)
    }
}

public func talosDay(_ date: Date = Date(), timeZone: TimeZone = .current) -> String {
    let formatter = DateFormatter()
    formatter.calendar = Calendar(identifier: .gregorian)
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = timeZone
    formatter.dateFormat = "yyyy-MM-dd"
    return formatter.string(from: date)
}
