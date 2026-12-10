import Foundation

/// A private, optional daily intention on this device. A guest has a separate history.
public enum EverydayPlan {
    public static let didChange = Notification.Name("TalosEverydayPlanDidChange")
    public enum Action: String, CaseIterable, Sendable {
        case walk, stretch, meal, rest
    }

    public struct Choice: Equatable, Sendable {
        public let action: Action
        public let done: Bool
        public init(_ action: Action, done: Bool = false) { self.action = action; self.done = done }
    }

    public enum Suggestion: Equatable, Sendable {
        case lowEnergy(Int)
        case repeated(Action, days: Int)

        public var action: Action {
            switch self {
            case .lowEnergy: .rest
            case let .repeated(action, _): action
            }
        }
    }

    private static func key(_ owner: String?) -> String {
        owner.map { "everyday.days.account." + $0 } ?? "everyday.days.guest"
    }

    public static func pauseKey(owner: String?) -> String {
        owner.map { "everyday.suggestionsPaused.account." + $0 } ?? "everyday.suggestionsPaused.guest"
    }

    private static func dismissalKey(_ owner: String?) -> String {
        owner.map { "everyday.dismissals.account." + $0 } ?? "everyday.dismissals.guest"
    }

    private static func dismissals(owner: String?, now: Date, zone: TimeZone,
                                   defaults: UserDefaults) -> [String: [String]] {
        let key = dismissalKey(owner)
        guard let stored = defaults.object(forKey: key) else { return [:] }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let rows = stored as? [String: Any] ?? [:]
        var recent: [String: [String]] = [:]
        for offset in 0..<7 {
            guard let date = calendar.date(byAdding: .day, value: -offset, to: now) else { continue }
            let day = talosDay(date, timeZone: zone)
            guard let values = rows[day] as? [Any] else { continue }
            let actions = Set(values.compactMap { $0 as? String }).intersection(Action.allCases.map(\.rawValue))
            if !actions.isEmpty { recent[day] = actions.sorted() }
        }
        if recent.isEmpty {
            defaults.removeObject(forKey: key)
        } else if (stored as? [String: [String]]) != recent {
            defaults.set(recent, forKey: key)
        }
        return recent
    }

    public static func hasDismissalsToday(owner: String?, now: Date = .now, zone: TimeZone = .current,
                                          defaults: UserDefaults = .standard) -> Bool {
        dismissals(owner: owner, now: now, zone: zone, defaults: defaults)[talosDay(now, timeZone: zone)] != nil
    }

    /// Pass nil to restore every suggestion dismissed on this local day.
    public static func updateDismissals(_ action: Action?, owner: String?, day: String, now: Date = .now,
                                        zone: TimeZone = .current, defaults: UserDefaults = .standard) {
        guard day == talosDay(now, timeZone: zone) else { return }
        var recent = dismissals(owner: owner, now: now, zone: zone, defaults: defaults)
        if let action {
            var actions = Set(recent[day] ?? [])
            guard actions.insert(action.rawValue).inserted else { return }
            recent[day] = actions.sorted()
        } else {
            guard recent.removeValue(forKey: day) != nil else { return }
        }
        if recent.isEmpty { defaults.removeObject(forKey: dismissalKey(owner)) }
        else { defaults.set(recent, forKey: dismissalKey(owner)) }
        NotificationCenter.default.post(name: didChange, object: nil)
    }

    public static func suggestion(owner: String?, energy: Int?, now: Date = .now,
                                  zone: TimeZone = .current, defaults: UserDefaults = .standard) -> Suggestion? {
        let dismissed = dismissals(owner: owner, now: now, zone: zone, defaults: defaults)
        guard !defaults.bool(forKey: pauseKey(owner: owner)) else { return nil }
        let span = week(now, zone: zone)
        let values = rows(owner: owner, defaults: defaults)
        guard decode(values[span.upperBound]) == nil else { return nil }
        let today = dismissed[span.upperBound] ?? []
        if let energy, (1...2).contains(energy) {
            return today.contains(Action.rest.rawValue) ? nil : .lowEnergy(energy)
        }

        var counts: [Action: Int] = [:]
        for (day, value) in values where span.contains(day) && day < span.upperBound {
            if let choice = decode(value), choice.done { counts[choice.action, default: 0] += 1 }
        }
        guard let highest = counts.values.max(), highest >= 2 else { return nil }
        let leaders = counts.filter { $0.value == highest }
        guard leaders.count == 1, let winner = leaders.first,
              !today.contains(winner.key.rawValue),
              dismissed.values.filter({ $0.contains(winner.key.rawValue) }).count < 2 else { return nil }
        return .repeated(winner.key, days: highest)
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
        NotificationCenter.default.post(name: didChange, object: nil)
    }

    public static func clear(owner: String?, defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: key(owner))
        defaults.removeObject(forKey: dismissalKey(owner))
        NotificationCenter.default.post(name: didChange, object: nil)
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
