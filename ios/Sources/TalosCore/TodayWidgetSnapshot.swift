import Foundation

/// The few Today values a home-screen widget may show. It is projected from the authenticated snapshot and carries
/// no account, club or free-text data.
public struct TodayWidgetSnapshot: Codable, Equatable, Sendable {
    public static let appGroupIdentifier = "group.cloud.stormlabs.talos.ios"
    public static let fileName = "today-widget.json"
    public static let widgetKind = "TalosTodayWidget"

    public let day: String
    public let language: String
    public let savedAt: Date
    public let readiness: String?
    public let checkedIn: Bool?
    public let eatenKcal: Double?
    public let targetKcal: Double?
    public let findingTitle: String?

    public init?(snapshot: TodaySnapshot) {
        guard let summary = try? snapshot.summary(), summary.day == snapshot.scope.day,
              ["en", "bg"].contains(snapshot.scope.language),
              summary.day.range(of: "^[0-9]{4}-[0-9]{2}-[0-9]{2}$", options: .regularExpression) != nil else { return nil }
        day = summary.day
        language = snapshot.scope.language
        savedAt = snapshot.savedAt
        readiness = summary.readiness.map(\.status).flatMap { ["good", "take_care", "still_learning", "normal"].contains($0) ? $0 : nil }
        checkedIn = summary.checkin?.done
        let eaten = summary.nutrition?.eaten.kcal
        eatenKcal = eaten.flatMap { $0.isFinite && $0 >= 0 ? $0 : nil }
        let target = summary.nutrition?.target?.kcal
        targetKcal = eatenKcal == nil ? nil : target.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
        // Something to watch first, else the first good finding; the body text never leaves the app.
        let top = summary.findings.first { $0.tone == "watch" } ?? summary.findings.first { $0.tone == "good" }
        let title = top?.title.trimmingCharacters(in: .whitespacesAndNewlines)
        findingTitle = title.flatMap { $0.isEmpty ? nil : String($0.prefix(120)) }
    }

    public func isCurrent(at date: Date = Date(), timeZone: TimeZone = .current) -> Bool {
        day == talosDay(date, timeZone: timeZone)
    }
}
