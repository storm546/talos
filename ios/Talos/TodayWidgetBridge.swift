import Foundation
import TalosCore
import WidgetKit

/// Mirrors the accepted Today snapshot into the App Group as a small projection for the widget.
/// Only the derived fields in `TodayWidgetSnapshot` are written, never tokens or raw responses.
enum TodayWidgetBridge {
    private static func url() -> URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: TodayWidgetSnapshot.appGroupIdentifier)?
            .appendingPathComponent(TodayWidgetSnapshot.fileName)
    }

    static func publish(_ snapshot: TodaySnapshot) {
        guard let url = url(), let projection = TodayWidgetSnapshot(snapshot: snapshot),
              let data = try? JSONEncoder().encode(projection),
              (try? data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])) != nil else { return }
        WidgetCenter.shared.reloadTimelines(ofKind: TodayWidgetSnapshot.widgetKind)
    }

    static func clear() {
        guard let url = url() else { return }
        try? FileManager.default.removeItem(at: url)
        WidgetCenter.shared.reloadTimelines(ofKind: TodayWidgetSnapshot.widgetKind)
    }
}
