import Foundation

public struct TrainingLoadSessionWrite: Codable, Equatable, Identifiable, Sendable {
    public typealias Kind = HealthWorkoutImport.Kind

    public enum ValidationError: Error, Equatable {
        case dateOutOfRange, invalidFields, restNeedsConfirmation
    }

    public let id: UUID
    public let day: String
    public let kind: Kind
    public let minutes: Int
    public let rpe: Int
    let body: Data

    public var isRest: Bool { minutes == 0 && rpe == 0 }

    public init(day: String, kind: Kind, minutes: Int, rpe: Int, confirmedRest: Bool = false,
                now: Date = .now) throws {
        guard Self.canLog(on: day, now: now) else { throw ValidationError.dateOutOfRange }
        guard (0...600).contains(minutes), (0...10).contains(rpe) else { throw ValidationError.invalidFields }
        let isRest = minutes == 0 && rpe == 0
        guard !isRest || confirmedRest else { throw ValidationError.restNeedsConfirmation }

        struct Payload: Encodable {
            let day: String
            let kind: Kind
            let minutes: Int
            let rpe: Int
            let source = "manual"
            let clientId: String
        }

        id = UUID()
        self.day = day
        self.kind = isRest ? .other : kind
        self.minutes = minutes
        self.rpe = rpe
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        body = try encoder.encode(Payload(day: day, kind: self.kind, minutes: minutes, rpe: rpe,
                                         clientId: id.uuidString.lowercased()))
    }

    public static func canLog(on day: String, now: Date = .now) -> Bool {
        guard day.utf8.count == 10,
              let date = try? Date.ISO8601FormatStyle(timeZone: .gmt).year().month().day().dateSeparator(.dash).parse(day),
              talosDay(date, timeZone: .gmt) == day else { return false }
        let earliest = talosDay(now.addingTimeInterval(-30 * 86_400), timeZone: .gmt)
        let latest = talosDay(now.addingTimeInterval(86_400), timeZone: .gmt)
        return (earliest...latest).contains(day)
    }

    func sameSession(as candidate: Self) -> Bool {
        day == candidate.day && kind == candidate.kind && minutes == candidate.minutes && rpe == candidate.rpe
    }

    func matches(_ receipt: TrainingLoadSession, athleteId: Int) -> Bool {
        receipt.id > 0 && receipt.athleteId == athleteId && receipt.day == day && receipt.kind == kind.rawValue &&
            receipt.minutes == minutes && receipt.rpe == rpe && receipt.source == "manual" &&
            receipt.clientId == id.uuidString.lowercased() && receipt.load == minutes * rpe
    }
}

public extension ClubAPI {
    func saveTrainingLoadSession(_ entry: TrainingLoadSessionWrite, session: ClubSession) async throws {
        guard session.server == server, session.user.role == "athlete", session.user.id > 0 else {
            throw ClubError.invalidResponse
        }
        let receipt: TrainingLoadSession = try await request("/api/training-sessions", method: "POST",
                                                             token: session.token, body: entry.body)
        guard entry.matches(receipt, athleteId: session.user.id) else { throw ClubError.invalidResponse }
    }

    func deleteTrainingLoadSession(_ entry: TrainingLoadSession, session: ClubSession) async throws {
        guard session.server == server, session.user.role == "athlete", session.user.id > 0,
              entry.athleteId == session.user.id, entry.id > 0, entry.source == "manual" else {
            throw ClubError.invalidResponse
        }
        do {
            try await requestWithoutResponse("/api/training-sessions/\(entry.id)", method: "DELETE", token: session.token)
        } catch ClubError.http(404) {
            // A previous DELETE may have succeeded before its response reached the app.
        }
    }
}
