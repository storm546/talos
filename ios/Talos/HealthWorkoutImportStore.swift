import CryptoKit
import Foundation
import TalosCore

@MainActor
final class HealthWorkoutImportStore {
    static let shared = HealthWorkoutImportStore()

    private var sending = Set<UUID>()

    private init() {}

    func pending(for session: ClubSession) throws -> [HealthWorkoutImport.Pending] {
        try read(ledgerFile(for: session)).pending
    }

    func review(_ workouts: [HealthWorkout], for session: ClubSession,
                now: Date = Date(), calendar: Calendar = .current) async throws -> HealthWorkoutImport.Review {
        let file = try ledgerFile(for: session)
        let candidates = try read(file).offers(workouts, knownStarts: [], now: now, calendar: calendar)
        if candidates.isEmpty { return HealthWorkoutImport.Review(offers: [], checkedServer: true) }

        let starts: [Date]
        do {
            starts = try await ClubAPI(server: session.server).healthWorkoutStarts(session: session, now: now, calendar: calendar)
        } catch is URLError {
            try Task.checkCancellation()
            return HealthWorkoutImport.Review(offers: try read(file).offers(candidates, knownStarts: [],
                                                                          now: now, calendar: calendar),
                                              checkedServer: false)
        } catch ClubError.http(let status) where status == 429 || (500...599).contains(status) {
            try Task.checkCancellation()
            return HealthWorkoutImport.Review(offers: try read(file).offers(candidates, knownStarts: [],
                                                                          now: now, calendar: calendar),
                                              checkedServer: false)
        }
        try Task.checkCancellation()
        // Another window may have handled a workout while this request was in flight.
        return HealthWorkoutImport.Review(offers: try read(file).offers(candidates, knownStarts: starts,
                                                                      now: now, calendar: calendar),
                                          checkedServer: true)
    }

    func dismiss(_ workout: HealthWorkout, for session: ClubSession) throws {
        let file = try ledgerFile(for: session)
        var ledger = try read(file)
        ledger.dismiss(workout)
        try save(ledger, to: file)
    }

    func enqueue(_ workout: HealthWorkout, kind: HealthWorkoutImport.Kind, minutes: Int, rpe: Int,
                 for session: ClubSession) throws -> HealthWorkoutImport.Pending {
        let file = try ledgerFile(for: session)
        var ledger = try read(file)
        let entry = try ledger.enqueue(workout, kind: kind, minutes: minutes, rpe: rpe)
        try save(ledger, to: file)
        return entry
    }

    func send(_ entry: HealthWorkoutImport.Pending,
              for session: ClubSession) async throws -> HealthWorkoutImport.Outcome {
        try Task.checkCancellation()
        let file = try ledgerFile(for: session)
        guard try read(file).pending.contains(entry) else { throw HealthWorkoutImport.ImportError.notPending }
        guard sending.insert(entry.id).inserted else { throw HealthWorkoutImport.ImportError.alreadySending }
        defer { sending.remove(entry.id) }

        let outcome: HealthWorkoutImport.Outcome
        do {
            try await ClubAPI(server: session.server).importHealthWorkout(entry, session: session)
            outcome = .saved
        } catch ClubError.erasedClientID {
            outcome = .erased
        }
        TodayOfflineCache.snapshot.invalidate(for: session)
        // Persist the receipt for the original owner even if the user left its screen.
        var ledger = try read(file)
        try ledger.complete(entry)
        try save(ledger, to: file)
        return outcome
    }

    /// Discard the local retry. An earlier unacknowledged request may have been accepted by the club.
    func discard(_ entry: HealthWorkoutImport.Pending, for session: ClubSession) throws {
        guard !sending.contains(entry.id) else { throw HealthWorkoutImport.ImportError.alreadySending }
        let file = try ledgerFile(for: session)
        var ledger = try read(file)
        try ledger.complete(entry)
        try save(ledger, to: file)
    }

    private func ledgerFile(for session: ClubSession) throws -> URL {
        guard session.user.role == "athlete", session.user.id > 0 else { throw ClubError.invalidResponse }
        var directory = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                     appropriateFor: nil, create: true)
            .appendingPathComponent("HealthWorkoutImports", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var attributes = URLResourceValues()
        attributes.isExcludedFromBackup = true
        try directory.setResourceValues(attributes)

        let digest = SHA256.hash(data: Data(session.owner.utf8)).map { String(format: "%02x", $0) }.joined()
        return directory.appendingPathComponent(digest).appendingPathExtension("json")
    }

    private func read(_ file: URL) throws -> HealthWorkoutImport.Ledger {
        do {
            return try JSONDecoder().decode(HealthWorkoutImport.Ledger.self, from: Data(contentsOf: file))
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return HealthWorkoutImport.Ledger()
        }
    }

    private func save(_ ledger: HealthWorkoutImport.Ledger, to file: URL) throws {
        try JSONEncoder().encode(ledger).write(to: file, options: [.atomic, .completeFileProtection])
    }
}
