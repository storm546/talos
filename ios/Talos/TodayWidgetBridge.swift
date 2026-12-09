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

    /// Private to the app: nonce, owner and day of the last published projection.
    private static func grantURL() -> URL? {
        try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            .appendingPathComponent("TodayCache/widget-link.json")
    }

    static func grant() -> WidgetLinkGrant? {
        guard let url = grantURL(), let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(WidgetLinkGrant.self, from: data)
    }

    static func publish(_ snapshot: TodaySnapshot) {
        guard let url = url(), let projection = TodayWidgetSnapshot(snapshot: snapshot, hidden: TodayLayoutStore.load(owner: snapshot.scope.owner).hidden),
              let data = try? JSONEncoder().encode(projection),
              (try? data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])) != nil else { return }
        // A failed grant write leaves an old grant whose nonce no longer matches the new projection.
        if let nonce = projection.linkNonce, let grantURL = grantURL(),
           let grant = try? JSONEncoder().encode(WidgetLinkGrant(nonce: nonce, owner: snapshot.scope.owner, day: projection.day)) {
            try? grant.write(to: grantURL, options: [.atomic, .completeFileProtection])
        }
        WidgetCenter.shared.reloadTimelines(ofKind: TodayWidgetSnapshot.widgetKind)
    }

    static func clear() {
        if let grantURL = grantURL() { try? FileManager.default.removeItem(at: grantURL) }
        guard let url = url() else { return }
        try? FileManager.default.removeItem(at: url)
        WidgetCenter.shared.reloadTimelines(ofKind: TodayWidgetSnapshot.widgetKind)
    }
}
