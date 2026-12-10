import Foundation

/// A private, optional daily intention on this device. A guest has a separate history.
public enum EverydayPlan {
    public enum Action: String, CaseIterable, Sendable {
        case walk, stretch, meal, rest
    }

    public struct Choice: Equatable, Sendable {
        public let action: Action
        public let done: Bool
        public init(_ action: Action, done: Bool = false) { self.action = action; self.done = done }
    }

    private static func key(_ owner: String?) -> String {
        owner.map { "everyday.days.account." + $0 } ?? "everyday.days.guest"
    }

    private static func rows(owner: String?, defaults: UserDefaults) -> [String: String] {
        defaults.dictionary(forKey: key(owner)) as? [String: String] ?? [:]
    }

    private static func decode(_ value: String?) -> Choice? {
        guard let value else { return nil }
        let pieces = value.split(separator: ":")
        guard let first = pieces.first, let action = Action(rawValue: String(first)) else { return nil }
        return Choice(action, done: pieces.count == 2 && pieces[1] == "done")
    }

    public static func choice(owner: String?, day: String, defaults: UserDefaults = .standard) -> Choice? {
        decode(rows(owner: owner, defaults: defaults)[day])
    }

    public static func save(_ choice: Choice?, owner: String?, day: String, now: Date = .now,
                            zone: TimeZone = .current, defaults: UserDefaults = .standard) {
        guard day == talosDay(now, timeZone: zone) else { return }
        let span = week(now, zone: zone)
        var values = rows(owner: owner, defaults: defaults).filter { span.contains($0.key) }
        values[day] = choice.map { $0.action.rawValue + ($0.done ? ":done" : "") }
        defaults.set(values, forKey: key(owner))
    }

    public static func clear(owner: String?, defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: key(owner))
    }

    public static func completedDays(owner: String?, now: Date = .now, zone: TimeZone = .current,
                                     defaults: UserDefaults = .standard) -> Int {
        let span = week(now, zone: zone)
        return rows(owner: owner, defaults: defaults).filter { span.contains($0.key) && decode($0.value)?.done == true }.count
    }

    private static func week(_ now: Date, zone: TimeZone) -> ClosedRange<String> {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let first = calendar.date(byAdding: .day, value: -6, to: now) ?? now
        return talosDay(first, timeZone: zone)...talosDay(now, timeZone: zone)
    }
}
