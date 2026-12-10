import Foundation
import Observation
import Security
import TalosCore

@MainActor
@Observable
final class ClubAccount {
    private static let key: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "cloud.stormlabs.talos.club",
        kSecAttrAccount as String: "active"
    ]
    private(set) var session: ClubSession?
    private(set) var sessionID = UUID()
    private(set) var assistant = AssistantChat()

    init() {
        var query = Self.key
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        if SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess, let data = item as? Data {
            session = try? JSONDecoder().decode(ClubSession.self, from: data)
        }
        TodayOfflineCache.snapshot.beginSession(session, restored: true)
    }

    func signIn(server: String, email: String, password: String, isCurrent: () -> Bool) async throws {
        let start = sessionID
        let api = ClubAPI(server: try ClubAPI.serverURL(server))
        let newSession = try await api.login(email: email, password: password)
        try Task.checkCancellation()
        guard start == sessionID, isCurrent() else { throw CancellationError() }
        try store(newSession)
        TodayOfflineCache.snapshot.beginSession(newSession)
        assistant = AssistantChat()
        sessionID = UUID()
        session = newSession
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
        let old = session
        try removeSession()
        if let old {
            Task { try? await ClubAPI(server: old.server).logout(token: old.token) }
        }
    }

    func expire(_ id: UUID) throws {
        guard id == sessionID else { return }
        try removeSession()
    }

    private func removeSession() throws {
        let status = SecItemDelete(Self.key as CFDictionary)
        if status != errSecItemNotFound { try Self.check(status) }
        CheckInReminder.shared.activate(nil)
        TodayOfflineCache.snapshot.beginSession(nil)
        assistant = AssistantChat()
        session = nil
        sessionID = UUID()
    }

    private static func check(_ status: OSStatus) throws {
        guard status == errSecSuccess else {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(status))
        }
    }
}
