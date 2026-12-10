import CryptoKit
import Foundation

/// Removes one athlete's owner-hashed files from Application Support.
///
/// Paths are built with the same owner digest the stores use, and only exact matches are removed.
/// Other owners, guest data, and sibling names are left alone. Missing paths count as already erased.
@MainActor
enum AthleteLocalDataErasure {
    enum Failure: Error, Equatable {
        case emptyOwner
    }

    /// Namespaces whose owner files are `<digest>.json`.
    static let fileNamespaces = [
        "StrengthWorkouts", "WorkoutReflections", "TrainingLoadSessions", "FieldTests",
        "OutdoorCardio", "StarterWorkouts", "PendingFoodLogs", "HealthWorkoutImports",
    ]

    /// Namespaces whose owner entries are `<digest>/` directories.
    static let directoryNamespaces = ["ReadinessJumps", "TechniqueJumps", "ProgressPhotos"]

    static let starterPreferencesNamespace = "StarterPreferences"

    /// Owner data this unit does not remove. Each needs its own owner-keyed resolution or migration.
    static let unresolvedLocations = [
        "ShoppingLists: store key is not proven to be owner-keyed",
        "TodayCache/snapshot.json: shared cache, not keyed by owner",
        "TalosPhoneDiagnostics: not keyed by owner",
        "UserDefaults starter.preferences.<digest>, today.layout.<digest>, week.selection.<digest>: not file storage",
        "Per-day meal drafts: no owner-keyed storage path found in the iOS sources",
    ]

    /// Removes files for the given owner and returns the URLs that existed and were removed.
    /// - Parameter supportRoot: Application Support root. `nil` resolves the app's real directory without creating it.
    /// - Throws: `Failure.emptyOwner` for an empty owner, or the underlying file-system error for any real disk failure.
    @discardableResult
    static func erase(owner: String, supportRoot: URL? = nil) throws -> [URL] {
        guard !owner.isEmpty else { throw Failure.emptyOwner }
        let root = try supportRoot ?? applicationSupportRoot()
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
        return removed
    }

    private static func applicationSupportRoot() throws -> URL {
        try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                    appropriateFor: nil, create: false)
    }

    private static func digest(_ value: String) -> String {
        SHA256.hash(data: Data(value.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    /// Returns `false` when the path is absent. Every other failure is thrown.
    private static func remove(_ url: URL) throws -> Bool {
        guard FileManager.default.fileExists(atPath: url.path) else { return false }
        do {
            try FileManager.default.removeItem(at: url)
            return true
        } catch let error as CocoaError where error.code == .fileNoSuchFile || error.code == .fileReadNoSuchFile {
            return false
        }
    }
}
