import Foundation

/// Reads workout summaries from a Huawei Health "motion path" JSON export.
/// Only start time, total time and sport type are read. Route points and
/// `detailData` are never copied out of the file.
public enum HuaweiMotionExport {
    public static let maxBytes = 20 * 1_024 * 1_024
    static let maxRecords = 20_000
    static let source = HealthSource(identifier: "com.huawei.health.export", name: "Huawei Health")
    // HKWorkoutActivityType.other. Huawei sport codes are not mapped, so no sport is claimed.
    static let otherActivity: UInt = 3_000

    public enum ParseError: Error, Equatable {
        case tooLarge, notJSON, unrecognized, nothingUsable
    }

    public struct Result: Sendable {
        public let workouts: [HealthWorkout]
        public let skipped: Int
    }

    public static func parse(_ data: Data, now: Date = Date()) throws -> Result {
        guard data.count <= maxBytes else { throw ParseError.tooLarge }
        guard let root = try? JSONSerialization.jsonObject(with: data) else { throw ParseError.notJSON }
        guard let items = root as? [Any], !items.isEmpty else { throw ParseError.unrecognized }

        var leaves: [[String: Any]] = []
        for item in items {
            guard let dict = item as? [String: Any] else { leaves.append([:]); continue }
            if let nested = dict["motionPathData"] as? [Any] {
                leaves += nested.map { $0 as? [String: Any] ?? [:] }
            } else {
                leaves.append(dict)
            }
            if leaves.count > maxRecords { throw ParseError.tooLarge }
        }

        var skipped = 0
        // key: start second -> durations seen
        var seen: [Int: [Int: HealthWorkout]] = [:]
        var ambiguous = Set<Int>()
        for leaf in leaves {
            guard let entry = entry(leaf, now: now) else { skipped += 1; continue }
            let startKey = Int(entry.start.timeIntervalSince1970)
            let durationKey = Int(entry.duration)
            if seen[startKey]?[durationKey] != nil { continue }
            if seen[startKey] != nil { ambiguous.insert(startKey) }
            seen[startKey, default: [:]][durationKey] = entry
        }
        var workouts: [HealthWorkout] = []
        for (start, byDuration) in seen {
            if ambiguous.contains(start) { skipped += byDuration.count } else { workouts += byDuration.values }
        }
        guard !workouts.isEmpty else { throw ParseError.nothingUsable }
        return Result(workouts: workouts.sorted { $0.start > $1.start }, skipped: skipped)
    }

    private static func entry(_ leaf: [String: Any], now: Date) -> HealthWorkout? {
        var summary: [String: Any] = [:]
        if let text = leaf["summaryData"] as? String {
            guard text.utf8.count <= 64 * 1_024,
                  let parsed = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any]
            else { return nil }
            summary = parsed
        }
        guard let startMs = number(leaf["startTime"] ?? summary["startTime"]),
              let totalMs = number(leaf["totalTime"] ?? summary["totalTime"]),
              (946_684_800_000...4_102_444_800_000).contains(startMs),
              (60_000..<36_060_000).contains(totalMs)
        else { return nil }
        let start = Date(timeIntervalSince1970: (startMs / 1_000).rounded(.down))
        let duration = (totalMs / 1_000).rounded(.down)
        let end = start.addingTimeInterval(duration)
        guard end <= now else { return nil }
        return HealthWorkout(id: stableID(start: start, duration: duration), start: start, duration: duration,
                             source: source, activity: otherActivity, end: end)
    }

    private static func number(_ value: Any?) -> Double? {
        let parsed: Double?
        switch value {
        case let number as NSNumber: parsed = number.doubleValue
        case let text as String: parsed = Double(text)
        default: parsed = nil
        }
        guard let parsed, parsed.isFinite else { return nil }
        return parsed
    }

    // Same workout in any export shape gets the same ID, so the journal can skip it later.
    static func stableID(start: Date, duration: TimeInterval) -> UUID {
        var bytes = [UInt8]()
        for word in ["huawei", String(Int(start.timeIntervalSince1970)), String(Int(duration))] {
            bytes += Array(word.utf8) + [0]
        }
        func fnv(_ seed: UInt64) -> [UInt8] {
            var hash = seed
            for byte in bytes { hash = (hash ^ UInt64(byte)) &* 0x100000001b3 }
            return (0..<8).map { UInt8(truncatingIfNeeded: hash >> (8 * UInt64($0))) }
        }
        var id = fnv(0xcbf29ce484222325) + fnv(0x84222325cbf29ce4)
        id[6] = (id[6] & 0x0f) | 0x50
        id[8] = (id[8] & 0x3f) | 0x80
        return UUID(uuid: (id[0], id[1], id[2], id[3], id[4], id[5], id[6], id[7],
                           id[8], id[9], id[10], id[11], id[12], id[13], id[14], id[15]))
    }
}
