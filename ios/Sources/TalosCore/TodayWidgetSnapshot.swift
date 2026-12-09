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
    /// False when readiness, sleep or check-in is hidden; nil in snapshots written before the field existed.
    public let readinessVisible: Bool?
    public let checkedIn: Bool?
    public let eatenKcal: Double?
    public let targetKcal: Double?
    public let findingTitle: String?
    /// Random per cache snapshot; proves a widget link came from the projection the app last published.
    public let linkNonce: String?

    public init?(snapshot: TodaySnapshot, linkNonce: String? = UUID().uuidString,
                 hidden: Set<TodayCard> = []) {
        guard let summary = try? snapshot.summary(), summary.day == snapshot.scope.day,
              ["en", "bg"].contains(snapshot.scope.language),
              summary.day.range(of: "^[0-9]{4}-[0-9]{2}-[0-9]{2}$", options: .regularExpression) != nil else { return nil }
        day = summary.day
        language = snapshot.scope.language
        savedAt = snapshot.savedAt
        // No link without a visible check-in card; a nil `checkedIn` already means "no entry", so the nonce carries it.
        self.linkNonce = hidden.contains(.checkIn) ? nil : linkNonce
        let readinessHidden = !hidden.isDisjoint(with: [.readiness, .sleep, .checkIn])
        readinessVisible = !readinessHidden
        readiness = readinessHidden ? nil : summary.readiness.map(\.status).flatMap { ["good", "take_care", "still_learning", "normal"].contains($0) ? $0 : nil }
        checkedIn = hidden.contains(.checkIn) ? nil : summary.checkin?.done
        let eaten = hidden.contains(.nutrition) ? nil : summary.nutrition?.eaten.kcal
        eatenKcal = eaten.flatMap { $0.isFinite && $0 >= 0 ? $0 : nil }
        let target = hidden.contains(.nutrition) ? nil : summary.nutrition?.target?.kcal
        targetKcal = eatenKcal == nil ? nil : target.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
        // Something to watch first, else the first good finding; the body text never leaves the app.
        // With anything hidden, only findings tagged with a known, visible card may surface.
        let findings = hidden.isEmpty ? summary.findings : summary.findings.filter {
            $0.card.flatMap(TodayCard.init(rawValue:)).map { !hidden.contains($0) } ?? false
        }
        let top = findings.first { $0.tone == "watch" } ?? findings.first { $0.tone == "good" }
        let title = top?.title.trimmingCharacters(in: .whitespacesAndNewlines)
        findingTitle = title.flatMap { $0.isEmpty ? nil : String($0.prefix(120)) }
    }

    public func isCurrent(at date: Date = Date(), timeZone: TimeZone = .current) -> Bool {
        day == talosDay(date, timeZone: timeZone)
    }

    /// Check-in link for the widget; nil when the projection carries no nonce.
    public var checkInURL: URL? {
        linkNonce.flatMap { WidgetCheckInLink(nonce: $0, day: day)?.url }
    }
}

/// What the app keeps privately (never in the App Group) about the last projection it published.
public struct WidgetLinkGrant: Codable, Equatable, Sendable {
    public let nonce: String
    public let owner: String
    public let day: String

    public init(nonce: String, owner: String, day: String) {
        self.nonce = nonce
        self.owner = owner
        self.day = day
    }
}

/// `talos://widget-checkin?nonce=<uuid>&day=<yyyy-MM-dd>`. Distinct from `talos://tool/checkin`, which is unchanged.
public struct WidgetCheckInLink: Equatable, Sendable {
    public let nonce: String
    public let day: String

    public init?(nonce: String, day: String) {
        guard UUID(uuidString: nonce) != nil,
              day.range(of: "^[0-9]{4}-[0-9]{2}-[0-9]{2}$", options: .regularExpression) != nil else { return nil }
        self.nonce = nonce
        self.day = day
    }

    public init?(url: URL) {
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              parts.scheme?.lowercased() == "talos", parts.host?.lowercased() == "widget-checkin",
              parts.user == nil, parts.password == nil, parts.port == nil,
              parts.path.isEmpty || parts.path == "/",
              let items = parts.queryItems, items.count == 2,
              let nonce = items.first(where: { $0.name == "nonce" })?.value,
              let day = items.first(where: { $0.name == "day" })?.value else { return nil }
        self.init(nonce: nonce, day: day)
    }

    public var url: URL? {
        var parts = URLComponents()
        parts.scheme = "talos"
        parts.host = "widget-checkin"
        parts.queryItems = [URLQueryItem(name: "nonce", value: nonce), URLQueryItem(name: "day", value: day)]
        return parts.url
    }

    /// True only for the last published projection, the signed-in athlete who owns it, and the current local day.
    public func isAuthorized(by grant: WidgetLinkGrant?, owner: String?, today: String) -> Bool {
        guard let grant, let owner else { return false }
        return grant.nonce.caseInsensitiveCompare(nonce) == .orderedSame && grant.owner == owner
            && grant.day == day && day == today
    }
}
