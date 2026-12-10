import CryptoKit
import Foundation
import TalosCore

/// Removes one athlete's owner-keyed local data from Application Support.
///
/// Athlete files are named by the SHA-256 of the account key, as the stores build them. Meal drafts are
/// keyed by `account key + "\n" + day`, so their day is read from the file and the name is recomputed before
/// deletion. Only exact matches are removed. Other accounts, guest data, unknown names, and undecodable
/// content are left alone. Missing paths count as already erased; every other file-system error is thrown.
@MainActor
enum AthleteLocalDataErasure {
    /// Namespaces whose owner files are `<digest>.json`.
    static let fileNamespaces = [
        "StrengthWorkouts", "WorkoutReflections", "TrainingLoadSessions", "FieldTests",
        "OutdoorCardio", "StarterWorkouts", "PendingFoodLogs", "HealthWorkoutImports",
    ]

    /// Namespaces whose owner entries are `<digest>/` directories.
    static let directoryNamespaces = ["ReadinessJumps", "TechniqueJumps", "ProgressPhotos"]

    /// Namespaces whose drafts are `<digest of owner + "\n" + day>.json`, where the JSON holds `day`.
    static let mealDraftNamespaces = ["MealPhotoReviews", "MealTextReviews"]

    static let starterPreferencesNamespace = "StarterPreferences"
    static let shoppingListsNamespace = "ShoppingLists"

    /// Removes the session owner's local data and returns the URLs that were removed or changed.
    /// - Parameter supportRoot: Application Support root. `nil` resolves the app's real directory without creating it.
    /// - Throws: the underlying file-system or store error for any failure other than an absent path.
    @discardableResult
    static func erase(session: ClubSession, supportRoot: URL? = nil) throws -> [URL] {
        let root = try supportRoot ?? applicationSupportRoot()
        let owner = session.owner
        let ownerDigest = digest(owner)

        var targets = fileNamespaces.map {
            root.appendingPathComponent($0, isDirectory: true)
                .appendingPathComponent(ownerDigest)
                .appendingPathExtension("json")
        }
        targets += directoryNamespaces.map {
            root.appendingPathComponent($0, isDirectory: true)
                .appendingPathComponent(ownerDigest, isDirectory: true)
        }
        // Starter preferences key the account scope, not the bare owner (see StarterPreferencesStore.scope).
        targets.append(
            root.appendingPathComponent(starterPreferencesNamespace, isDirectory: true)
                .appendingPathComponent(digest("account\n" + owner))
                .appendingPathExtension("json")
        )

        var removed: [URL] = []
        for url in targets {
            if try remove(url) { removed.append(url) }
        }
        for namespace in mealDraftNamespaces {
            removed += try eraseMealDrafts(in: root.appendingPathComponent(namespace, isDirectory: true), owner: owner)
        }
        if try eraseShoppingList(session: session, root: root) {
            removed.append(shoppingListsFile(root: root))
        }
        return removed
    }

    private static func applicationSupportRoot() throws -> URL {
        try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                    appropriateFor: nil, create: false)
    }

    private static func digest(_ value: String) -> String {
        SHA256.hash(data: Data(value.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    /// Deletes a draft only when its JSON `day` reproduces the file name for this owner.
    /// Undecodable files are kept, since their day cannot be proven. Read errors are thrown.
    private static func eraseMealDrafts(in directory: URL, owner: String) throws -> [URL] {
        let entries: [URL]
        do {
            entries = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return []
        }
        var removed: [URL] = []
        for url in entries where url.pathExtension == "json" {
            let data = try Data(contentsOf: url)
            guard let day = try? JSONDecoder().decode(DayOnly.self, from: data).day else { continue }
            guard url.lastPathComponent == digest(owner + "\n" + day) + ".json" else { continue }
            if try remove(url) { removed.append(url) }
        }
        return removed
    }

    /// Clears only this session's shopping list through the store. Returns `false` when nothing was stored for it.
    private static func eraseShoppingList(session: ClubSession, root: URL) throws -> Bool {
        let store = ShoppingListStore(directory: root.appendingPathComponent(shoppingListsNamespace, isDirectory: true))
        guard try !store.load(for: session).items.isEmpty else { return false }
        try store.update(for: session) { $0 = ShoppingList() }
        return true
    }

    private static func shoppingListsFile(root: URL) -> URL {
        root.appendingPathComponent(shoppingListsNamespace, isDirectory: true).appendingPathComponent("lists.json")
    }

    /// Returns `false` when the path is absent. Every other failure is thrown.
    private static func remove(_ url: URL) throws -> Bool {
        do {
            try FileManager.default.removeItem(at: url)
            return true
        } catch let error as CocoaError where error.code == .fileNoSuchFile || error.code == .fileReadNoSuchFile {
            return false
        }
    }

    private struct DayOnly: Decodable {
        let day: String
    }
}
