import Foundation
import TalosCore

@MainActor
enum TodayOfflineCache {
    static let snapshot = TodaySnapshotCache(defaults: .standard, file: {
        var directory = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                     appropriateFor: nil, create: true)
            .appendingPathComponent("TodayCache", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var attributes = URLResourceValues()
        attributes.isExcludedFromBackup = true
        try directory.setResourceValues(attributes)
        return directory.appendingPathComponent("snapshot.json")
    }, onSave: { TodayWidgetBridge.publish($0) }, onClear: { TodayWidgetBridge.clear() })
}
