import Foundation
import Observation
import Security
import TalosCore

@MainActor
@Observable
final class ClubAccount {
    /// Progress of the athlete-initiated erasure as the Profile screen reports it.
    enum Erasure: Equatable {
        case idle
        /// Marker is set; the request is running or must be retried. Sign-in and sign-out are blocked.
        case pending
        /// The server refused with 403/404 before erasing. The session was restored and nothing was removed.
        case rejected
        /// The network failed or was cancelled. The marker and retry session are kept.
        case interrupted
        /// The server answered 401. Local records were erased, but the remote result is unconfirmed.
        case unconfirmed
        /// The server confirmed the erasure and local records were removed.
        case erased
    }

    /// Local purge could not finish. The marker and retry session are kept.
    private struct LocalPurgeFailed: Error {}

    enum ErasureBlocked: Error {
        case pending
    }

    private static let key: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "cloud.stormlabs.talos.club",
        kSecAttrAccount as String: "active"
    ]
    private(set) var session: ClubSession?
    private(set) var sessionID = UUID()
    private(set) var assistant = AssistantChat()
    private(set) var erasure: Erasure = .idle
    /// Kept only in memory and the Keychain so a pending erasure can retry. `nil` when nothing is pending.
    private var retrySession: ClubSession?

    var erasurePending: Bool { erasure == .pending || erasure == .interrupted }

    init() {
        var query = Self.key
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        var stored: ClubSession?
        if SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess, let data = item as? Data {
            stored = try? JSONDecoder().decode(ClubSession.self, from: data)
        }
        // A marker, or a failed marker lookup, quarantines the stored session before any UI can use it.
        if let stored, (try? AthleteErasureMarker.contains(owner: stored.owner)) != false {
            retrySession = stored
            erasure = .interrupted
            TodayOfflineCache.snapshot.beginSession(nil)
        } else {
            session = stored
            TodayOfflineCache.snapshot.beginSession(stored, restored: true)
        }
    }

    func signIn(server: String, email: String, password: String, isCurrent: () -> Bool) async throws {
        guard !erasurePending else { throw ErasureBlocked.pending }
        let start = sessionID
        let api = ClubAPI(server: try ClubAPI.serverURL(server))
        let newSession = try await api.login(email: email, password: password)
        try Task.checkCancellation()
        guard start == sessionID, isCurrent(), !erasurePending else { throw CancellationError() }
        try finishOrphanErasure(for: newSession)
        try store(newSession)
        TodayOfflineCache.snapshot.beginSession(newSession)
        assistant = AssistantChat()
        sessionID = UUID()
        session = newSession
        erasure = .idle
    }

    /// Finishes a local purge interrupted after the Keychain item was removed and before the marker was cleared.
    /// Uses only the new sign-in's owner and makes no request, so the new token is never sent for erasure.
    private func finishOrphanErasure(for value: ClubSession) throws {
        guard try AthleteErasureMarker.contains(owner: value.owner) else { return }
        try purgeLocal(value)
        try AthleteErasureMarker.clear(owner: value.owner)
    }

    func setHealthSteps(_ enabled: Bool, for id: UUID) throws {
        guard id == sessionID, var current = session, current.user.role == "athlete" else {
            throw CancellationError()
        }
        current.showsHealthSteps = enabled
        try store(current)
        session = current
    }

    func setHealthWorkoutSuggestions(_ enabled: Bool, for id: UUID) throws {
        guard id == sessionID, var current = session, current.user.role == "athlete" else {
            throw CancellationError()
        }
        current.showsHealthWorkoutSuggestions = enabled
        try store(current)
        session = current
    }

    private func store(_ value: ClubSession) throws {
        let record = try JSONEncoder().encode(value)
        let changes: [String: Any] = [
            kSecValueData as String: record,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        ]
        let updated = SecItemUpdate(Self.key as CFDictionary, changes as CFDictionary)
        if updated == errSecItemNotFound {
            let item = Self.key.merging(changes) { _, value in value }
            try Self.check(SecItemAdd(item as CFDictionary, nil))
        } else {
            try Self.check(updated)
        }
    }

    func signOut() throws {
        guard !erasurePending else { throw ErasureBlocked.pending }
        let old = session
        try removeSession()
        if let old {
            Task { try? await ClubAPI(server: old.server).logout(token: old.token) }
        }
    }

    func expire(_ id: UUID) throws {
        guard id == sessionID, !erasurePending else { return }
        try removeSession()
    }

    /// Starts the athlete-only erasure after the user confirmed it. The marker is written before the request.
    /// Throws when the marker cannot be written; in that case nothing is sent and the session stays usable.
    /// `id` is the `sessionID` captured when the confirmation was shown; a different account is not erased.
    func beginAthleteErasure(for id: UUID) async throws {
        guard id == sessionID, !erasurePending, let current = session, current.user.role == "athlete" else { return }
        try AthleteErasureMarker.set(owner: current.owner)
        retrySession = current
        quarantine()
        erasure = .pending
        await runErasure(current)
    }

    /// Resumes an interrupted erasure. `.pending` is excluded so repeated taps cannot run two DELETE requests.
    func retryAthleteErasure() async {
        guard erasure == .interrupted, let pending = retrySession else { return }
        erasure = .pending
        await runErasure(pending)
    }

    private func runErasure(_ target: ClubSession) async {
        let outcome: Outcome
        do {
            try await ClubAPI(server: target.server).eraseAthleteData(session: target)
            outcome = .erased
        } catch let ClubError.http(code) where code == 401 {
            outcome = .unauthorized
        } catch let ClubError.http(code) where code == 403 || code == 404 {
            outcome = .rejected
        } catch {
            outcome = .interrupted
        }

        switch outcome {
        case .erased:
            finishLocalErasure(target, then: .erased)
        case .unauthorized:
            finishLocalErasure(target, then: .unconfirmed)
        case .rejected:
            // The server did not erase anything, so restore the session without purging local files.
            do {
                try AthleteErasureMarker.clear(owner: target.owner)
            } catch {
                erasure = .interrupted
                return
            }
            retrySession = nil
            restore(target)
            erasure = .rejected
        case .interrupted:
            erasure = .interrupted
        }
    }

    /// Erases local files, then removes the Keychain session, and only then clears the marker.
    /// Any failure keeps the marker and the retry session so the erasure can be finished later.
    private func finishLocalErasure(_ target: ClubSession, then result: Erasure) {
        do {
            try purgeLocal(target)
            let deleted = SecItemDelete(Self.key as CFDictionary)
            if deleted != errSecItemNotFound { try Self.check(deleted) }
            try AthleteErasureMarker.clear(owner: target.owner)
        } catch {
            erasure = .interrupted
            return
        }
        retrySession = nil
        erasure = result
    }

    /// Removes the account's files, legacy and current starter preferences, and the Today widget snapshot.
    private func purgeLocal(_ target: ClubSession) throws {
        try AthleteLocalDataErasure.erase(session: target)
        guard StarterPreferencesStore.clear(owner: target.owner) else { throw LocalPurgeFailed() }
        TodayWidgetBridge.clear()
    }

    /// Clears the live session and its scoped state while keeping the Keychain item.
    private func quarantine() {
        CheckInReminder.shared.activate(nil)
        TodayOfflineCache.snapshot.beginSession(nil)
        assistant = AssistantChat()
        session = nil
        sessionID = UUID()
    }

    private func restore(_ value: ClubSession) {
        session = value
        TodayOfflineCache.snapshot.beginSession(value)
        assistant = AssistantChat()
        sessionID = UUID()
    }

    private func removeSession() throws {
        let status = SecItemDelete(Self.key as CFDictionary)
        if status != errSecItemNotFound { try Self.check(status) }
        quarantine()
    }

    private static func check(_ status: OSStatus) throws {
        guard status == errSecSuccess else {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(status))
        }
    }

    private enum Outcome {
        case erased, unauthorized, rejected, interrupted
    }
}
