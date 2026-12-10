import CryptoKit
import Observation
import SwiftUI
import TalosCore
import UIKit
import UserNotifications

@MainActor
@Observable
final class CheckInReminder {
    enum Status { case off, checking, scheduled, blocked, failed }

    struct NotificationTap: Equatable {
        let identifier: String
        let scope: String
    }

    static let shared = CheckInReminder()
    nonisolated static let prefix = "talos.checkin-reminder."

    private(set) var status = Status.off
    private(set) var tap: NotificationTap?

    private var owner: String?
    private var operation = UUID()
    private let defaults = UserDefaults.standard
    private let center = UNUserNotificationCenter.current()

    private var scheduledID: String? { defaults.string(forKey: "reminder.activeRequest") }
    private var scheduledOwner: String? { defaults.string(forKey: "reminder.activeOwner") }

    private init() {}

    func activate(_ session: ClubSession?) {
        let next = Self.scope(session)
        if owner != next {
            operation = UUID()
            status = next.flatMap { defaults.object(forKey: preferenceKey($0)) as? Int } == nil ? .off : .checking
        }
        owner = next
        if let scheduledOwner, scheduledOwner != next { cancelScheduled() }
    }

    func minutes(for session: ClubSession?) -> Int? {
        guard let scope = Self.scope(session),
              let minutes = defaults.object(forKey: preferenceKey(scope)) as? Int,
              (0..<1440).contains(minutes) else { return nil }
        return minutes
    }

    func choose(_ minutes: Int, session: ClubSession?, locale: Locale) async {
        guard let scope = Self.scope(session), scope == owner, (0..<1440).contains(minutes) else { return }
        defaults.set(minutes, forKey: preferenceKey(scope))
        await sync(session, locale: locale, requestAccess: true)
    }

    func disable(_ session: ClubSession?) {
        guard let scope = Self.scope(session), scope == owner else { return }
        operation = UUID()
        defaults.removeObject(forKey: preferenceKey(scope))
        cancelScheduled()
        status = .off
    }

    func sync(_ session: ClubSession?, locale: Locale, requestAccess: Bool = false) async {
        let scope = Self.scope(session)
        guard scope == owner else { return }
        operation = UUID()
        let current = operation

        guard let scope, let minutes = minutes(for: session) else {
            cancelScheduled()
            let pending = await center.pendingNotificationRequests().filter { $0.identifier.hasPrefix(Self.prefix) }
            guard operation == current, !Task.isCancelled else { return }
            center.removePendingNotificationRequests(withIdentifiers: pending.map(\.identifier))
            status = .off
            return
        }

        status = .checking
        do {
            if requestAccess {
                let initial = await center.notificationSettings()
                guard operation == current, !Task.isCancelled else { return }
                if initial.authorizationStatus == .notDetermined {
                    _ = try await center.requestAuthorization(options: [.alert, .sound])
                }
            }

            let settings = await center.notificationSettings()
            guard operation == current, !Task.isCancelled else { return }
            switch settings.authorizationStatus {
            case .authorized, .provisional, .ephemeral:
                if settings.alertSetting != .enabled && settings.notificationCenterSetting != .enabled {
                    cancelScheduled()
                    status = .blocked
                    return
                }
            case .notDetermined, .denied:
                cancelScheduled()
                status = .blocked
                return
            @unknown default:
                cancelScheduled()
                status = .blocked
                return
            }

            let language = locale.language.languageCode?.identifier == "bg" ? "bg" : "en"
            let pending = await center.pendingNotificationRequests().filter { $0.identifier.hasPrefix(Self.prefix) }
            guard operation == current, !Task.isCancelled else { return }

            let matching = pending.first { request in
                request.identifier == scheduledID &&
                    request.content.userInfo["scope"] as? String == scope &&
                    request.content.userInfo["language"] as? String == language &&
                    request.content.userInfo["minutes"] as? Int == minutes
            }
            center.removePendingNotificationRequests(withIdentifiers: pending.filter { $0.identifier != matching?.identifier }
                .map(\.identifier))
            if let matching {
                rememberRequest(matching.identifier, owner: scope)
                status = .scheduled
                return
            }

            cancelScheduled()
            let bundle = Bundle.main.path(forResource: language, ofType: "lproj").flatMap(Bundle.init(path:)) ?? .main
            let content = UNMutableNotificationContent()
            content.title = bundle.localizedString(forKey: "reminders.notification.title", value: nil, table: "Reminders")
            content.body = bundle.localizedString(forKey: "reminders.notification.body", value: nil, table: "Reminders")
            content.sound = .default
            content.userInfo = ["scope": scope, "language": language, "minutes": minutes]
            // Leave time zone unspecified so the trigger follows the current local clock.
            let wallTime = DateComponents(hour: minutes / 60, minute: minutes % 60)
            let trigger = UNCalendarNotificationTrigger(dateMatching: wallTime, repeats: true)
            let identifier = Self.prefix + UUID().uuidString
            rememberRequest(identifier, owner: scope)
            do {
                try await center.add(UNNotificationRequest(identifier: identifier, content: content, trigger: trigger))
            } catch {
                if scheduledID == identifier { cancelScheduled() }
                throw error
            }
            guard operation == current, !Task.isCancelled else {
                if scheduledID != identifier {
                    center.removePendingNotificationRequests(withIdentifiers: [identifier])
                }
                return
            }
            status = .scheduled
        } catch {
            if operation == current, !Task.isCancelled { status = .failed }
        }
    }

    func handleTap(identifier: String, scope: String) {
        tap = NotificationTap(identifier: identifier, scope: scope)
    }

    func receiveTap(for session: ClubSession?) -> Bool {
        guard let tap else { return false }
        self.tap = nil
        return tap.identifier == scheduledID && tap.scope == Self.scope(session) && minutes(for: session) != nil
    }

    private static func scope(_ session: ClubSession?) -> String? {
        guard let session, session.user.role == "athlete", session.user.id > 0 else { return nil }
        return SHA256.hash(data: Data(session.owner.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    private func preferenceKey(_ owner: String) -> String { "reminder.minutes." + owner }

    private func rememberRequest(_ identifier: String, owner: String) {
        defaults.set(identifier, forKey: "reminder.activeRequest")
        defaults.set(owner, forKey: "reminder.activeOwner")
    }

    private func cancelScheduled() {
        if let scheduledID {
            center.removePendingNotificationRequests(withIdentifiers: [scheduledID])
            center.removeDeliveredNotifications(withIdentifiers: [scheduledID])
        }
        defaults.removeObject(forKey: "reminder.activeRequest")
        defaults.removeObject(forKey: "reminder.activeOwner")
    }
}

final class CheckInReminderDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    func application(_ application: UIApplication, configurationForConnecting session: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: nil, sessionRole: session.role)
        if session.role == .windowApplication {
            configuration.delegateClass = TalosShortcutSceneDelegate.self
        }
        return configuration
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler completion: @escaping (UNNotificationPresentationOptions) -> Void) {
        let isReminder = notification.request.identifier.hasPrefix(CheckInReminder.prefix)
        completion(isReminder ? [.banner, .list, .sound] : [])
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler completion: @escaping () -> Void) {
        let request = response.notification.request
        if response.actionIdentifier == UNNotificationDefaultActionIdentifier,
           request.identifier.hasPrefix(CheckInReminder.prefix),
           let scope = request.content.userInfo["scope"] as? String {
            let identifier = request.identifier
            Task { @MainActor in CheckInReminder.shared.handleTap(identifier: identifier, scope: scope) }
        }
        completion()
    }
}
