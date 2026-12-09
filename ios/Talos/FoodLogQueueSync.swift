import CryptoKit
import Foundation
import Network
import SwiftUI
import TalosCore

@MainActor
enum PendingFoodLogs {
    static let queue = FoodLogQueue(onServerChange: { TodayOfflineCache.snapshot.invalidate(for: $0) }) { session in
        var directory = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                     appropriateFor: nil, create: true)
            .appendingPathComponent("PendingFoodLogs", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try directory.setResourceValues(values)
        // Keep the previous single-item filename so an upgrade can finish its pending submission.
        let digest = SHA256.hash(data: Data(session.owner.utf8)).map { String(format: "%02x", $0) }.joined()
        return directory.appendingPathComponent(digest).appendingPathExtension("json")
    }
}

@MainActor
private struct FoodLogQueueSync: ViewModifier {
    private struct Trigger: Equatable {
        let id: UUID
        let active: Bool
    }

    @Environment(\.scenePhase) private var scenePhase
    let account: ClubAccount

    func body(content: Content) -> some View {
        let trigger = Trigger(id: account.sessionID, active: scenePhase == .active)
        content.task(id: trigger) {
            guard trigger.active, let session = account.session, session.user.role == "athlete",
                  account.sessionID == trigger.id else { return }
            for await online in connectivity() where online {
                guard !Task.isCancelled, account.sessionID == trigger.id else { return }
                let report = await PendingFoodLogs.queue.flush(for: session)
                guard !Task.isCancelled, account.sessionID == trigger.id else { return }
                if report.failure as? ClubError == .http(401) {
                    try? account.expire(trigger.id)
                    return
                }
            }
        }
    }

    private func connectivity() -> AsyncStream<Bool> {
        AsyncStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
            let monitor = NWPathMonitor()
            monitor.pathUpdateHandler = { path in continuation.yield(path.status == .satisfied) }
            continuation.onTermination = { _ in monitor.cancel() }
            monitor.start(queue: DispatchQueue(label: "Talos.FoodLogConnectivity"))
        }
    }
}

extension View {
    @MainActor
    func syncPendingFoodLogs(account: ClubAccount) -> some View {
        modifier(FoodLogQueueSync(account: account))
    }
}
