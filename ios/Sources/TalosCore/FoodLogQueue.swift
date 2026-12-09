import Foundation

#if os(iOS)
import Observation
#endif

#if os(iOS)
@Observable
#endif
@MainActor
public final class FoodLogQueue {
    public struct Entry: Codable, Identifiable, Sendable {
        public let id: String
        public let day: String
        public let meal: NutritionDiary.Meal
        public let grams: Double?
        public let kcal: Double?
        public let nameBg: String?
        public let nameEn: String?
        public fileprivate(set) var copyFromDay: String? = nil
        public fileprivate(set) var photoEntryIDs: [String]? = nil
        public fileprivate(set) var rejection: Int?
        let body: Data
    }

    public enum QueueError: Error, Equatable {
        case wrongAccount, invalidQuickEntry, full, sending, notRetryable
    }

    public enum Outcome: Equatable, Sendable {
        case saved, erased, rejected(Int)
    }

    public struct Report {
        public fileprivate(set) var outcomes: [String: Outcome] = [:]
        public fileprivate(set) var failure: (any Error)?
    }

    private struct LegacyPending: Decodable {
        let write: NutritionDiary.FoodLogWrite
        let nameBg: String?
        let nameEn: String?
    }

    private let fileForSession: (ClubSession) throws -> URL
    private let onServerChange: (ClubSession) -> Void
    private var sendingOwners = Set<String>()
    private var revisions: [String: Int] = [:]
    private var serverRevisions: [String: Int] = [:]

    public init(onServerChange: @escaping (ClubSession) -> Void = { _ in },
                fileForSession: @escaping (ClubSession) throws -> URL) {
        self.fileForSession = fileForSession
        self.onServerChange = onServerChange
    }

    public func revision(for session: ClubSession?) -> Int {
        session.map { revisions[$0.owner] ?? 0 } ?? 0
    }

    public func serverRevision(for session: ClubSession?) -> Int {
        session.map { serverRevisions[$0.owner] ?? 0 } ?? 0
    }

    public func isSending(for session: ClubSession?) -> Bool {
        session.map { sendingOwners.contains($0.owner) } ?? false
    }

    public func entries(for session: ClubSession) throws -> [Entry] {
        try load(file(for: session))
    }

    @discardableResult
    public func enqueue(_ write: NutritionDiary.FoodLogWrite, nameBg: String?, nameEn: String?,
                        for session: ClubSession) throws -> Entry {
        try append(catalogueEntry(write, nameBg: nameBg, nameEn: nameEn), for: session)
    }

    @discardableResult
    public func enqueueQuick(day: String, meal: NutritionDiary.Meal, label: String, kcal: Double,
                             protein: Double, carbs: Double, fat: Double, allowZeroEnergy: Bool = false,
                             for session: ClubSession) throws -> Entry {
        struct QuickEntry: Encodable {
            let clientId: String
            let day: String
            let meal: NutritionDiary.Meal
            let label: String
            let kcal: Double
            let proteinG: Double
            let carbsG: Double
            let fatG: Double
        }

        let name = label.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name.unicodeScalars.count <= 100, (0...10_000).contains(kcal), kcal > 0 || allowZeroEnergy,
              [protein, carbs, fat].allSatisfy({ (0...1_000).contains($0) }) else {
            throw QueueError.invalidQuickEntry
        }
        let id = UUID().uuidString.lowercased()
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        let body = try encoder.encode(QuickEntry(clientId: id, day: day, meal: meal, label: name, kcal: kcal,
                                                  proteinG: protein, carbsG: carbs, fatG: fat))
        return try append(Entry(id: id, day: day, meal: meal, grams: nil, kcal: kcal,
                                nameBg: name, nameEn: name, body: body), for: session)
    }

    public func discard(_ entry: Entry, for session: ClubSession) throws {
        guard !isSending(for: session) else { throw QueueError.sending }
        try update(entry.id, for: session, outcome: nil)
    }

    public func enqueueCopy(_ meal: NutritionDiary.RecentMeal, to day: String, for session: ClubSession) throws -> Entry {
        struct Copy: Encodable {
            let fromDay: String
            let toDay: String
            let fromMeal: NutritionDiary.Meal
            let toMeal: NutritionDiary.Meal
            let clientId: String
        }
        guard meal.day < day, AthleteWeightHistory.date(meal.day) != nil, AthleteWeightHistory.date(day) != nil,
              !meal.entries.isEmpty, meal.entries.allSatisfy({ $0.athleteId == session.user.id &&
                  $0.day == meal.day && $0.meal == meal.meal }) else { throw QueueError.wrongAccount }
        if let prior = try entries(for: session).first(where: {
            $0.copyFromDay == meal.day && $0.day == day && $0.meal == meal.meal
        }) {
            return prior
        }
        let id = UUID().uuidString.lowercased()
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        let body = try encoder.encode(Copy(fromDay: meal.day, toDay: day, fromMeal: meal.meal, toMeal: meal.meal, clientId: id))
        return try append(Entry(id: id, day: day, meal: meal.meal, grams: nil, kcal: nil, nameBg: nil,
                                nameEn: nil, copyFromDay: meal.day, body: body), for: session)
    }

    public func enqueueMealPhoto(_ draft: ReviewedMealPhoto, for session: ClubSession) throws -> Entry {
        let picked = draft.rows.filter(\.picked)
        guard AthleteWeightHistory.date(draft.day) != nil, (1...15).contains(picked.count),
              Set(picked.map(\.id)).count == picked.count else { throw QueueError.invalidQuickEntry }
        let id = draft.id.uuidString.lowercased()
        if let prior = try entries(for: session).first(where: { $0.id == id }) { return prior }
        let values = try picked.map { try $0.payload(day: draft.day, meal: draft.meal) }
        let body = try JSONSerialization.data(withJSONObject: ["entries": values], options: .sortedKeys)
        return try append(Entry(id: id, day: draft.day, meal: draft.meal, grams: nil, kcal: nil, nameBg: nil,
                                nameEn: nil, photoEntryIDs: picked.map { $0.id.uuidString.lowercased() }, body: body),
                          for: session)
    }

    public func retryAfterConsent(_ entry: Entry, for session: ClubSession) throws {
        guard !isSending(for: session) else { throw QueueError.sending }
        let url = try file(for: session)
        var entries = try load(url)
        guard let index = entries.firstIndex(where: { $0.id == entry.id && $0.rejection == 403 }) else {
            throw QueueError.notRetryable
        }
        entries[index].rejection = nil
        try save(entries, to: url, owner: session.owner)
    }

    public func flush(for session: ClubSession) async -> Report {
        await flush(for: session, send: Self.submit)
    }

    func flush(for session: ClubSession, send: (Entry, ClubSession) async throws -> Void) async -> Report {
        guard sendingOwners.insert(session.owner).inserted else { return Report() }
        defer { sendingOwners.remove(session.owner) }

        var report = Report()
        do {
            // Re-read after each response so a food queued while a previous upload is in flight can follow it.
            while let next = try entries(for: session).first(where: { $0.rejection == nil }) {
                try Task.checkCancellation()
                let result: Outcome
                do {
                    try await send(next, session)
                    result = .saved
                } catch ClubError.erasedClientID {
                    result = .erased
                } catch ClubError.http(let status)
                    where (400...499).contains(status) && ![401, 408, 429].contains(status) {
                    result = .rejected(status)
                }
                report.outcomes[next.id] = result
                if result == .saved || result == .erased { onServerChange(session) }
                try update(next.id, for: session, outcome: result)
            }
        } catch {
            report.failure = error
        }
        return report
    }

    private static func submit(_ entry: Entry, _ session: ClubSession) async throws {
        let api = ClubAPI(server: session.server)
        if let ids = entry.photoEntryIDs {
            let rows: [NutritionDiary.Entry] = try await api.request("/api/food-logs/batch", method: "POST",
                                                                     token: session.token, body: entry.body)
            guard rows.count == ids.count, Set(rows.compactMap(\.submissionID)) == Set(ids),
                  rows.allSatisfy({ $0.id > 0 && $0.athleteId == session.user.id && $0.day == entry.day && $0.meal == entry.meal }) else {
                throw ClubError.invalidResponse
            }
            return
        }
        if entry.copyFromDay != nil {
            let rows: [NutritionDiary.Entry] = try await api.request("/api/food-logs/copy", method: "POST",
                                                                     token: session.token, body: entry.body)
            guard !rows.isEmpty, rows.allSatisfy({ $0.id > 0 && $0.athleteId == session.user.id &&
                $0.day == entry.day && $0.meal == entry.meal && $0.clientId?.hasPrefix(entry.id + ":") == true
            }) else { throw ClubError.invalidResponse }
            return
        }
        let receipt: NutritionDiary.Entry = try await api.request("/api/food-logs", method: "POST",
                                                                   token: session.token, body: entry.body)
        guard receipt.id > 0, receipt.athleteId == session.user.id, receipt.day == entry.day,
              receipt.clientId == entry.id else { throw ClubError.invalidResponse }
    }

    private func append(_ entry: Entry, for session: ClubSession) throws -> Entry {
        let url = try file(for: session)
        var entries = try load(url)
        if let existing = entries.first(where: { $0.id == entry.id }) { return existing }
        guard entries.count < 500 else { throw QueueError.full }
        entries.append(entry)
        try save(entries, to: url, owner: session.owner)
        return entry
    }

    private func update(_ id: String, for session: ClubSession, outcome: Outcome?) throws {
        let url = try file(for: session)
        var entries = try load(url)
        guard let index = entries.firstIndex(where: { $0.id == id }) else { return }
        if case .rejected(let status) = outcome {
            entries[index].rejection = status
        } else {
            entries.remove(at: index)
        }
        if outcome == .saved || outcome == .erased { serverRevisions[session.owner, default: 0] += 1 }
        try save(entries, to: url, owner: session.owner)
    }

    private func file(for session: ClubSession) throws -> URL {
        guard session.user.role == "athlete", session.user.id > 0 else { throw QueueError.wrongAccount }
        return try fileForSession(session)
    }

    private func load(_ file: URL) throws -> [Entry] {
        let data: Data
        do {
            data = try Data(contentsOf: file)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return []
        }
        let decoder = JSONDecoder()
        if let queue = try? decoder.decode([Entry].self, from: data) { return queue }
        let legacy = try decoder.decode(LegacyPending.self, from: data)
        return [try catalogueEntry(legacy.write, nameBg: legacy.nameBg, nameEn: legacy.nameEn)]
    }

    private func catalogueEntry(_ write: NutritionDiary.FoodLogWrite, nameBg: String?,
                                nameEn: String?) throws -> Entry {
        Entry(id: write.submissionID, day: write.day, meal: write.meal, grams: write.grams, kcal: nil,
              nameBg: nameBg, nameEn: nameEn, body: try write.payload())
    }

    private func save(_ entries: [Entry], to file: URL, owner: String) throws {
        let data = try JSONEncoder().encode(entries)
        #if os(iOS)
        try data.write(to: file, options: [.atomic, .completeFileProtection])
        #else
        try data.write(to: file, options: .atomic)
        #endif
        revisions[owner, default: 0] += 1
    }
}
