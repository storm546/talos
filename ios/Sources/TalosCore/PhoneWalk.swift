import Foundation

/// A walk uses the local day at start, including when it crosses midnight or a time zone.
public struct PhoneWalk: Codable, Equatable, Sendable {
    public let id: UUID
    public let start: Date
    public let day: String
    public var end: Date?

    public init(start: Date, zone: TimeZone = .current) {
        id = UUID()
        self.start = start
        day = talosDay(start, timeZone: zone)
    }

    /// Core Motion keeps at most seven days. A partial interval cannot represent the whole walk.
    func hasHistory(at now: Date) -> Bool {
        now >= start && now.timeIntervalSince(start) < 7 * 86_400
    }

    func historyInterval(at now: Date) -> DateInterval? {
        guard let end, start < end, end <= now, hasHistory(at: now) else { return nil }
        return DateInterval(start: start, end: end)
    }

    public enum Reading: Codable, Equatable, Sendable {
        case steps(Int), noReading, denied, unavailable

        public init(steps: Int?) {
            if let steps, steps >= 0 { self = .steps(steps) }
            else { self = .noReading }
        }
    }

    public func canCompleteIntention(owner: String?, now: Date, zone: TimeZone = .current,
                                     defaults: UserDefaults = .standard) -> Bool {
        end != nil && day == talosDay(now, timeZone: zone)
            && EverydayPlan.choice(owner: owner, day: day, defaults: defaults) == .init(.walk)
    }

    @MainActor
    public func completeIntention(owner: String?, now: Date, zone: TimeZone = .current,
                                  defaults: UserDefaults = .standard) {
        guard canCompleteIntention(owner: owner, now: now, zone: zone, defaults: defaults) else { return }
        EverydayPlan.save(.init(.walk, done: true), owner: owner, day: day,
                          now: now, zone: zone, defaults: defaults)
    }
}
