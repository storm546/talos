import CryptoKit
import Foundation

/// Durable, token-free record that a native athlete erasure for one `ClubSession.owner` started
/// and has not finished. Each marker is an empty, file-protected file named by the SHA-256 of the
/// owner string, so separate servers and accounts never share a marker.
enum AthleteErasureMarker {
    private static let namespace = "AthleteErasure"

    static func set(owner: String, supportRoot: URL? = nil) throws {
        let url = try markerURL(owner: owner, supportRoot: supportRoot, create: true)
        try Data().write(to: url, options: [.atomic, .completeFileProtection])
    }

    static func contains(owner: String, supportRoot: URL? = nil) throws -> Bool {
        let url = try markerURL(owner: owner, supportRoot: supportRoot, create: false)
        do {
            _ = try FileManager.default.attributesOfItem(atPath: url.path)
            return true
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile {
            return false
        }
    }

    static func clear(owner: String, supportRoot: URL? = nil) throws {
        let url = try markerURL(owner: owner, supportRoot: supportRoot, create: false)
        do {
            try FileManager.default.removeItem(at: url)
        } catch let error as CocoaError where error.code == .fileNoSuchFile || error.code == .fileReadNoSuchFile {
            return
        }
    }

    private static func markerURL(owner: String, supportRoot: URL?, create: Bool) throws -> URL {
        let root = try supportRoot ?? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                              appropriateFor: nil, create: create)
        var directory = root.appendingPathComponent(namespace, isDirectory: true)
        if create {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            var attributes = URLResourceValues()
            attributes.isExcludedFromBackup = true
            try directory.setResourceValues(attributes)
        }
        let digest = SHA256.hash(data: Data(owner.utf8)).map { String(format: "%02x", $0) }.joined()
        return directory.appendingPathComponent(digest).appendingPathExtension("marker")
    }
}
