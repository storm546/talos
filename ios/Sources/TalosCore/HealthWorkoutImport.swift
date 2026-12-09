import Foundation

public enum HealthWorkoutImport {
    public enum Kind: String, Codable, CaseIterable, Identifiable, Sendable {
        case practice, gym, match, conditioning, other

        public var id: String { rawValue }
    }

    public enum Outcome: Equatable, Sendable {
        case saved, erased
    }

    public enum ImportError: Error, Equatable {
        case invalidWorkout, invalidFields, alreadyHandled, notPending, alreadySending
    }

    public struct Review: Sendable {
        public let offers: [HealthWorkout]
        public let checkedServer: Bool

        public init(offers: [HealthWorkout], checkedServer: Bool) {
            self.offers = offers
            self.checkedServer = checkedServer
        }
    }

    public struct Pending: Codable, Equatable, Identifiable, Sendable {
        public let id: UUID
        public let day: String
        public let kind: Kind
        public let minutes: Int
        public let rpe: Int
        fileprivate let localWorkout: Handled

        // Save the bytes before the first request and reuse them even if the app's encoder changes.
        fileprivate let body: Data

        fileprivate init(workout: HealthWorkout, kind: Kind, minutes: Int, rpe: Int, timeZone: TimeZone) throws {
            id = UUID()
            day = talosDay(workout.start, timeZone: timeZone)
            self.kind = kind
            self.minutes = minutes
            self.rpe = rpe
            localWorkout = Handled(workout)

            struct Payload: Encodable {
                let day: String
                let kind: Kind
                let minutes: Int
                let rpe: Int
                let source = "manual"
                let clientId: String
            }
            let encoder = JSONEncoder()
            encoder.keyEncodingStrategy = .convertToSnakeCase
            body = try encoder.encode(Payload(day: day, kind: kind, minutes: minutes, rpe: rpe,
                                              clientId: id.uuidString.lowercased()))
        }
    }

    fileprivate struct Handled: Codable, Equatable, Sendable {
        let id: UUID
        let start: Date

        init(_ workout: HealthWorkout) {
            id = workout.id
            start = workout.start
        }

        func matches(_ workout: HealthWorkout) -> Bool {
            id == workout.id || HealthWorkoutImport.matches(workout, start: start)
        }
    }

    public struct Ledger: Codable, Sendable {
        public private(set) var pending: [Pending] = []
        private var handled: [Handled] = []

        public init() {}

        public func offers(_ workouts: [HealthWorkout], knownStarts: [Date], now: Date = Date(),
                           calendar: Calendar = .current) -> [HealthWorkout] {
            var listed = Set<UUID>()
            return workouts.filter { workout in
                HealthWorkoutImport.isRecent(workout, now: now, calendar: calendar) &&
                    !contains(workout) &&
                    !knownStarts.contains(where: { HealthWorkoutImport.matches(workout, start: $0) })
            }.sorted { $0.start > $1.start }.filter { listed.insert($0.id).inserted }
        }

        public mutating func dismiss(_ workout: HealthWorkout) {
            if !contains(workout) { markHandled(Handled(workout)) }
        }

        public mutating func enqueue(_ workout: HealthWorkout, kind: Kind, minutes: Int, rpe: Int,
                                     now: Date = Date(), calendar: Calendar = .current) throws -> Pending {
            guard HealthWorkoutImport.isRecent(workout, now: now, calendar: calendar) else {
                throw ImportError.invalidWorkout
            }
            guard (1...600).contains(minutes), (0...10).contains(rpe) else { throw ImportError.invalidFields }
            guard !contains(workout) else { throw ImportError.alreadyHandled }
            let item = try Pending(workout: workout, kind: kind, minutes: minutes, rpe: rpe, timeZone: calendar.timeZone)
            pending.append(item)
            return item
        }

        public mutating func complete(_ item: Pending) throws {
            guard let index = pending.firstIndex(of: item) else { throw ImportError.notPending }
            pending.remove(at: index)
            markHandled(item.localWorkout)
        }

        private func contains(_ workout: HealthWorkout) -> Bool {
            handled.contains { $0.matches(workout) } || pending.contains { $0.localWorkout.matches(workout) }
        }

        private mutating func markHandled(_ entry: Handled) {
            handled.append(entry)
            // Health offers cover today and yesterday. Keep the same bounded history as Android.
            if handled.count > 50 { handled.removeFirst(handled.count - 50) }
        }
    }

    public static func activeMinutes(_ workout: HealthWorkout) -> Int? {
        guard (60..<36_060).contains(workout.duration) else { return nil }
        return Int(workout.duration / 60)
    }

    private static func isRecent(_ workout: HealthWorkout, now: Date, calendar: Calendar) -> Bool {
        return workout.start >= firstDay(now: now, calendar: calendar) &&
            workout.start < workout.end && workout.end <= now &&
            activeMinutes(workout) != nil
    }

    private static func matches(_ workout: HealthWorkout, start: Date) -> Bool {
        abs(workout.start.timeIntervalSince(start)) <= 300
    }

    private static func firstDay(now: Date, calendar: Calendar) -> Date {
        let midnight = calendar.startOfDay(for: now)
        return calendar.date(byAdding: .day, value: -1, to: midnight) ?? midnight
    }

    // Use the ordinary local-day view window. HealthKit values do not determine the request dates.
    static func serverDays(now: Date, calendar: Calendar) -> ClosedRange<String> {
        let utc = TimeZone.gmt
        let first = firstDay(now: now, calendar: calendar).addingTimeInterval(-300)
        let last = now.addingTimeInterval(300)
        return talosDay(first, timeZone: utc)...talosDay(last, timeZone: utc)
    }

    static func serverStart(_ text: String) throws -> Date {
        let parser = ISO8601DateFormatter()
        parser.formatOptions.insert(.withFractionalSeconds)
        if let date = parser.date(from: text) { return date }
        parser.formatOptions.remove(.withFractionalSeconds)
        guard let date = parser.date(from: text) else { throw ClubError.invalidResponse }
        return date
    }

    // The local HealthKit ID, source and timestamps are intentionally outside these bytes.
    static func payload(for pending: Pending) -> Data { pending.body }
}

public extension ClubAPI {
    func healthWorkoutStarts(session: ClubSession, now: Date = Date(), calendar: Calendar = .current) async throws -> [Date] {
        try validateHealthWorkoutSession(session)
        let days = HealthWorkoutImport.serverDays(now: now, calendar: calendar)
        struct Row: Decodable {
            let id: Int
            let athleteId: Int
            let startedAt: String
        }

        let limit = 100
        var offset = 0
        var starts: [Date] = []
        var seen = Set<Int>()
        while true {
            try Task.checkCancellation()
            let rows: [Row] = try await request("/api/workouts", token: session.token, query: [
                URLQueryItem(name: "athlete_id", value: String(session.user.id)),
                URLQueryItem(name: "from", value: days.lowerBound),
                URLQueryItem(name: "to", value: days.upperBound),
                URLQueryItem(name: "limit", value: String(limit)),
                URLQueryItem(name: "offset", value: String(offset))
            ])
            guard rows.count <= limit, rows.allSatisfy({ $0.id > 0 && $0.athleteId == session.user.id }) else {
                throw ClubError.invalidResponse
            }
            let next = rows.filter { seen.insert($0.id).inserted }
            starts += try next.map { try HealthWorkoutImport.serverStart($0.startedAt) }
            if rows.count < limit { return starts }
            guard !next.isEmpty else { throw ClubError.invalidResponse }
            offset += rows.count
        }
    }

    func importHealthWorkout(_ entry: HealthWorkoutImport.Pending,
                             session: ClubSession) async throws {
        try validateHealthWorkoutSession(session)
        struct Receipt: Decodable {
            let id: Int
            let athleteId: Int
            let day: String
            let kind: HealthWorkoutImport.Kind
            let minutes: Int
            let rpe: Int
            let source: String
            let clientId: String
        }
        let receipt: Receipt = try await request("/api/training-sessions", method: "POST", token: session.token,
                                                 body: HealthWorkoutImport.payload(for: entry))
        guard receipt.id > 0, receipt.athleteId == session.user.id, receipt.day == entry.day,
              receipt.kind == entry.kind, receipt.minutes == entry.minutes, receipt.rpe == entry.rpe,
              receipt.source == "manual", receipt.clientId == entry.id.uuidString.lowercased() else {
            throw ClubError.invalidResponse
        }
    }

    private func validateHealthWorkoutSession(_ session: ClubSession) throws {
        guard session.server == server, session.user.role == "athlete", session.user.id > 0 else {
            throw ClubError.invalidResponse
        }
    }
}
