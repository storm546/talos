import Observation
import UIKit

@MainActor
@Observable
final class TalosToolShortcuts {
    struct Selection: Equatable {
        let id = UUID()
        let tool: TalosTool
    }

    static let shared = TalosToolShortcuts()
    private(set) var selection: Selection?

    private init() {}

    func receive(_ item: UIApplicationShortcutItem) -> Bool {
        guard let tool = TalosTool.shortcut(item.type) else { return false }
        selection = Selection(tool: tool)
        return true
    }

    func take() -> TalosTool? {
        defer { selection = nil }
        return selection?.tool
    }
}

@MainActor
final class TalosShortcutSceneDelegate: NSObject, UIWindowSceneDelegate {
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        if let item = options.shortcutItem {
            _ = TalosToolShortcuts.shared.receive(item)
        }
    }

    func windowScene(_ windowScene: UIWindowScene, performActionFor shortcutItem: UIApplicationShortcutItem,
                     completionHandler: @escaping (Bool) -> Void) {
        completionHandler(TalosToolShortcuts.shared.receive(shortcutItem))
    }
}
