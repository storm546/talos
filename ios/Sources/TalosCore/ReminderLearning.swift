import Foundation

/// Only opted-in, manually saved check-ins from the current local day enter this history.
public enum ReminderLearning {
    private static func preference(_ owner: String) -> String { "adaptive.reminder.enabled." + owner }
    private static func history(_ owner: String) -> String { "adaptive.reminder.hours." + owner }

    public static func enabled(_ owner: String, defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: preference(owner))
    }

    public static func setEnabled(_ enabled: Bool, owner: String, defaults: UserDefaults = .standard) {
        defaults.set(enabled, forKey: preference(owner))
        if !enabled { defaults.removeObject(forKey: history(owner)) }
    }

    private static func recent(_ owner: String, now: Date, zone: TimeZone,
                               defaults: UserDefaults) -> [String: Int] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let first = calendar.date(byAdding: .day, value: -13, to: now)!
        let days = talosDay(first, timeZone: zone)...talosDay(now, timeZone: zone)
        return (defaults.dictionary(forKey: history(owner)) as? [String: Int] ?? [:])
            .filter { days.contains($0.key) && (0..<24).contains($0.value) }
    }

    public static func record(owner: String, day: String, now: Date = .now,
                              zone: TimeZone = .current, defaults: UserDefaults = .standard) {
        guard enabled(owner, defaults: defaults), day == talosDay(now, timeZone: zone) else { return }
        var rows = recent(owner, now: now, zone: zone, defaults: defaults)
        guard rows[day] == nil else { return }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        rows[day] = calendar.component(.hour, from: now)
        defaults.set(rows, forKey: history(owner))
    }

    public static func suggestedMinutes(owner: String, now: Date = .now, zone: TimeZone = .current,
                                        defaults: UserDefaults = .standard) -> Int? {
        guard enabled(owner, defaults: defaults) else { return nil }
        let rows = recent(owner, now: now, zone: zone, defaults: defaults)
        let hours = rows.keys.sorted().suffix(3).compactMap { rows[$0] }
        guard hours.count == 3, let first = hours.first, hours.allSatisfy({ $0 == first }) else { return nil }
        return first * 60
    }
}
