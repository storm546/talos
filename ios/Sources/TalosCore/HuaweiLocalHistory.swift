import Foundation

/// On-device list of Huawei workouts the person chose to keep. Only a stable ID,
/// start time and duration are stored. Nothing here is sent to a server.
public struct HuaweiLocalHistory: Sendable {
    public struct Entry: Codable, Equatable, Identifiable, Sendable {
        public let id: UUID
        public let start: Date
        public let duration: TimeInterval
    }

    public static let cap = 500
    public let file: URL

    public init(file: URL) { self.file = file }

    /// Guests and each server account get separate files. Server owners contain "#",
    /// so the guest key can never equal one.
    public static func ownerKey(_ serverOwner: String?) -> String { serverOwner ?? "guest" }

    public func entries() throws -> [Entry] {
        guard FileManager.default.fileExists(atPath: file.path) else { return [] }
        let decoded = try JSONDecoder().decode([Entry].self, from: Data(contentsOf: file))
        return Array(decoded.sorted { $0.start > $1.start }.prefix(Self.cap))
    }

    /// Returns how many workouts are new and still kept after the cap.
    @discardableResult
    public func add(_ workouts: [HealthWorkout], now: Date = Date()) throws -> Int {
        let existing = try entries()
        var known = Set(existing.map(\.id))
        var merged = existing
        for workout in workouts where !known.contains(workout.id)
            && workout.start <= now && (60..<36_060).contains(workout.duration) {
            known.insert(workout.id)
            merged.append(Entry(id: workout.id, start: workout.start, duration: workout.duration))
        }
        merged = Array(merged.sorted { $0.start > $1.start }.prefix(Self.cap))
        let kept = Set(merged.map(\.id))
        let added = workouts.reduce(into: Set<UUID>()) { if kept.contains($1.id) { $0.insert($1.id) } }
            .subtracting(existing.map(\.id)).count
        if added > 0 { try write(merged) }
        return added
    }

    public func clear() throws {
        if FileManager.default.fileExists(atPath: file.path) { try FileManager.default.removeItem(at: file) }
    }

    public static func minutes(_ entries: [Entry], lastDays days: Int = 7, now: Date = Date()) -> Int {
        let from = now.addingTimeInterval(-Double(days) * 86_400)
        let seconds = entries.reduce(0.0) { total, entry in
            let start = max(from, entry.start)
            let end = min(now, entry.start.addingTimeInterval(entry.duration))
            return total + max(0, end.timeIntervalSince(start))
        }
        return Int(seconds / 60)
    }

    private func write(_ entries: [Entry]) throws {
        #if os(iOS)
        let options: Data.WritingOptions = [.atomic, .completeFileProtection]
        #else
        let options: Data.WritingOptions = [.atomic]
        #endif
        try JSONEncoder().encode(entries).write(to: file, options: options)
    }
}
