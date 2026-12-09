import Foundation

public struct HealthWeightWrite: Encodable, Sendable {
    private enum CodingKeys: String, CodingKey { case kg }

    public let day: String
    public let kg: Double

    public init?(date: Date, kg: Double, now: Date = .now, timeZone: TimeZone = .current) {
        guard kg.isFinite, (20...400).contains(kg) else { return nil }
        let day = talosDay(date, timeZone: timeZone)
        guard Self.allowedDays(now: now).contains(day) else { return nil }
        self.day = day
        self.kg = kg
    }

    static func allowedDays(now: Date) -> ClosedRange<String> {
        // The diary date is local. The server checks its 30-day write window in UTC.
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = .gmt
        let today = utc.startOfDay(for: now)
        let first = utc.date(byAdding: .day, value: -30, to: today) ?? today
        let last = utc.date(byAdding: .day, value: 1, to: today) ?? today
        return talosDay(first, timeZone: utc.timeZone)...talosDay(last, timeZone: utc.timeZone)
    }

    var path: String { "/api/me/weights/\(day)" }

    public static func parseKilograms(_ text: String, locale: Locale) -> Double? {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let separator = locale.decimalSeparator ?? "."
        let normalized = cleaned.replacingOccurrences(of: separator, with: ".").replacingOccurrences(of: ",", with: ".")
        var ascii = ""
        for character in normalized {
            if character == "." {
                ascii.append(".")
            } else if let value = character.wholeNumberValue, (0...9).contains(value) {
                ascii += String(value)
            } else {
                return nil
            }
        }
        guard let value = Double(ascii), value.isFinite, (20...400).contains(value) else { return nil }
        return value
    }
}

public extension ClubAPI {
    func saveHealthWeight(_ write: HealthWeightWrite, session: ClubSession) async throws {
        struct Receipt: Decodable {
            let athleteId: Int
            let day: String
            let kg: Double
        }

        guard session.server == server, session.user.id > 0, session.user.role == "athlete" else {
            throw ClubError.invalidResponse
        }
        let receipt: Receipt = try await request(write.path, method: "PUT", token: session.token,
                                                 body: JSONEncoder().encode(write))
        guard receipt.athleteId == session.user.id, receipt.day == write.day, receipt.kg == write.kg
        else { throw ClubError.invalidResponse }
    }
}
