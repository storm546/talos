import Foundation
import TalosCore

/// Yoga settings and the last 60 sessions, kept on the phone per person (guest or club account).
@MainActor
enum YogaStore {
    struct Record: Codable, Equatable {
        var settings = YogaSettings()
        var history: [YogaEntry] = []
        var last: String?
    }

    private static let namespace = "Yoga"

    private static func file(_ owner: String?) throws -> URL {
        try StrengthWorkoutStore.protectedFile(in: namespace, owner: owner.map { "account\n" + $0 } ?? "guest")
    }

    static func load(owner: String?) -> Record {
        guard let url = try? file(owner), let data = try? Data(contentsOf: url),
              let record = try? JSONDecoder().decode(Record.self, from: data) else { return Record() }
        return record
    }

    @discardableResult
    static func save(_ record: Record, owner: String?) -> Bool {
        guard let data = try? JSONEncoder().encode(record), let url = try? file(owner) else { return false }
        return (try? data.write(to: url, options: [.atomic, .completeFileProtection])) != nil
    }

    /// Adds a finished session once; a second save of the same start is ignored.
    static func record(_ entry: YogaEntry, owner: String?) -> Record {
        var record = load(owner: owner)
        guard !record.history.contains(where: { Int($0.at.timeIntervalSince1970) == Int(entry.at.timeIntervalSince1970) }) else {
            return record
        }
        record.history = Array((record.history + [entry]).suffix(60))
        record.last = entry.option
        save(record, owner: owner)
        return record
    }
}
