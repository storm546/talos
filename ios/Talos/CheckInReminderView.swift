import SwiftUI
import TalosCore
import UIKit

@MainActor
struct CheckInReminderView: View {
    @Environment(ClubAccount.self) private var account
    @Environment(\.locale) private var locale
    @Environment(\.openURL) private var openURL
    @State private var reminder = CheckInReminder.shared
    @State private var time = Self.date(minutes: 7 * 60 + 30)
    @State private var saving = false
    @State private var learnTiming = false

    var body: some View {
        Form {
            Section {
                DatePicker(selection: $time, displayedComponents: .hourAndMinute) {
                    Text("reminders.time", tableName: "Reminders")
                }
                .environment(\.timeZone, .gmt)
                .accessibilityIdentifier("check-in-reminder-time")
                Button {
                    Task { await save() }
                } label: {
                    Text("reminders.save", tableName: "Reminders")
                }
                .disabled(saving)
                .accessibilityIdentifier("check-in-reminder-save")
                if reminder.minutes(for: account.session) != nil {
                    Button(role: .destructive) {
                        reminder.disable(account.session)
                    } label: {
                        Text("reminders.disable", tableName: "Reminders")
                    }
                    .disabled(saving)
                    .accessibilityIdentifier("check-in-reminder-disable")
                }
            } footer: {
                Text("reminders.note", tableName: "Reminders")
            }

            if let session = account.session {
                Section {
                    Toggle(isOn: Binding(get: { learnTiming }, set: { enabled in
                        guard account.session?.owner == session.owner else { return }
                        ReminderLearning.setEnabled(enabled, owner: session.owner)
                        learnTiming = enabled
                    })) { Text("reminders.learn", tableName: "Reminders") }
                    if learnTiming, let minutes = ReminderLearning.suggestedMinutes(owner: session.owner),
                       reminder.minutes(for: session) != minutes {
                        Button {
                            time = Self.date(minutes: minutes)
                        } label: {
                            let suggestedTime = String(format: "%02d:00", minutes / 60)
                            Text("reminders.suggest \(suggestedTime)", tableName: "Reminders")
                        }
                    }
                } footer: { Text("reminders.learn.note", tableName: "Reminders") }
            }
            Section {
                switch reminder.status {
                case .off:
                    Text("reminders.off", tableName: "Reminders")
                case .checking:
                    ProgressView { Text("reminders.checking", tableName: "Reminders") }
                case .scheduled:
                    Text("reminders.scheduled", tableName: "Reminders")
                case .blocked:
                    Text("reminders.blocked", tableName: "Reminders")
                    Button {
                        if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
                    } label: {
                        Text("reminders.settings", tableName: "Reminders")
                    }
                case .failed:
                    Text("reminders.failed", tableName: "Reminders")
                }
            }
        }
        .navigationTitle(Text("reminders.title", tableName: "Reminders"))
        .onChange(of: account.sessionID, initial: true) { _, _ in
            learnTiming = account.session.map { ReminderLearning.enabled($0.owner) } ?? false
            time = Self.date(minutes: reminder.minutes(for: account.session) ?? (7 * 60 + 30))
        }
        .onAppear {
            if let minutes = reminder.minutes(for: account.session) { time = Self.date(minutes: minutes) }
        }
    }

    private func save() async {
        guard !saving else { return }
        saving = true
        defer { saving = false }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let wallTime = calendar.dateComponents([.hour, .minute], from: time)
        guard let hour = wallTime.hour, let minute = wallTime.minute else { return }
        await reminder.choose(hour * 60 + minute, session: account.session, locale: locale)
    }

    private static func date(minutes: Int) -> Date {
        Date(timeIntervalSinceReferenceDate: TimeInterval(minutes * 60))
    }
}

@MainActor
struct CheckInReminderLifecycle: ViewModifier {
    private struct Sync: Equatable {
        let session: UUID
        let locale: Locale
        let phase: ScenePhase
    }

    private struct CheckInRoute: Identifiable {
        let id = UUID()
        let session: UUID
        let day: String
    }

    @Environment(ClubAccount.self) private var account
    @Environment(\.locale) private var locale
    @Environment(\.scenePhase) private var phase
    @State private var reminder = CheckInReminder.shared
    @State private var route: CheckInRoute?

    func body(content: Content) -> some View {
        content
            .onChange(of: account.sessionID, initial: true) { _, session in
                reminder.activate(account.session)
                if route?.session != session { route = nil }
            }
            .task(id: Sync(session: account.sessionID, locale: locale, phase: phase)) {
                if phase == .active {
                    reminder.activate(account.session)
                    await reminder.sync(account.session, locale: locale)
                }
            }
            .onChange(of: reminder.tap, initial: true) { _, _ in
                if reminder.receiveTap(for: account.session) {
                    route = CheckInRoute(session: account.sessionID, day: talosDay())
                }
            }
            .sheet(item: $route) { route in
                NavigationStack {
                    CheckInView(day: route.day) {}
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button("common.cancel") { self.route = nil }
                            }
                        }
                }
            }
    }
}
