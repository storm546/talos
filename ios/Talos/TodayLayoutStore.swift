import CryptoKit
import Foundation
import TalosCore

/// Per-account Today card layout. Only the layout is stored; the key is a hash of the session owner and no token is kept.
enum TodayLayoutStore {
    private static func key(_ owner: String) -> String {
        "today.layout." + SHA256.hash(data: Data(owner.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    static func load(owner: String, defaults: UserDefaults = .standard) -> TodayLayout {
        guard let data = defaults.data(forKey: key(owner)),
              let layout = try? JSONDecoder().decode(TodayLayout.self, from: data) else { return TodayLayout() }
        return layout
    }

    static func save(_ layout: TodayLayout, owner: String, defaults: UserDefaults = .standard) {
        if layout == TodayLayout() { defaults.removeObject(forKey: key(owner)) }
        else if let data = try? JSONEncoder().encode(layout) { defaults.set(data, forKey: key(owner)) }
    }
}
