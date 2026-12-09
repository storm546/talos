import SwiftUI
import TalosCore

@MainActor
struct SleepHistoryView: View {
    @Environment(ClubAccount.self) private var account

    var body: some View {
        Group {
            if let session = account.session, session.user.role == "athlete" {
                SleepHistoryContent(session: session, sessionID: account.sessionID)
                    .id(account.sessionID)
            } else {
                List { sleepText("sleep.athleteRequired") }
            }
        }
        .navigationTitle(sleepText("sleep.title"))
        .navigationBarTitleDisplayMode(.inline)
        .privacySensitive()
    }
}

@MainActor
private struct SleepHistoryContent: View {
    let session: ClubSession
    let sessionID: UUID

    @Environment(ClubAccount.self) private var account
    @Environment(\.locale) private var locale
    @Environment(\.scenePhase) private var scenePhase
    @State private var day = talosDay()
    @State private var revision = 0
    @State private var history: SleepHistory?
    @State private var failed = false

    private struct Request: Equatable {
        let day: String
        let revision: Int
    }

    var body: some View {
        List {
            Section {
                sleepText("sleep.intro")
                NavigationLink {
                    CheckInView(day: day) { revision += 1 }
                } label: {
                    sleepText("sleep.log")
                }
                .accessibilityIdentifier("sleep-open-check-in")
            }
            if let history, account.sessionID == sessionID {
                averages(history)
                Section {
                    ForEach(history.recentDays, id: \.self) { date in
                        row(date, night: history.nights.first { $0.day == date })
                    }
                } header: { sleepText("sleep.lastWeek") }
                Section { sleepText("sleep.source") }
            } else if failed {
                Section {
                    sleepText("sleep.unavailable")
                    Button { revision += 1 } label: { sleepText("sleep.retry") }
                        .accessibilityIdentifier("sleep-retry")
                }
            } else {
                ProgressView { sleepText("sleep.loading") }
            }
        }
        .task(id: Request(day: day, revision: revision)) { await load() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { day = talosDay() }
        }
    }

    private func averages(_ history: SleepHistory) -> some View {
        Section {
            average("sleep.weekAverage", minutes: history.recentAverageMinutes, count: history.recentCount, of: 7)
            average("sleep.referenceAverage", minutes: history.referenceAverageMinutes,
                    count: history.referenceCount, of: 28)
        } header: { sleepText("sleep.timeInBed") }
    }

    private func average(_ label: LocalizedStringKey, minutes: Int?, count: Int, of days: Int) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                sleepText(label)
                Spacer()
                if let minutes { duration(minutes) } else { sleepText("sleep.none") }
            }
            Text("sleep.nightsLogged \(count) \(days)", tableName: "SleepHistory")
                .font(.footnote).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }

    private func row(_ date: String, night: SleepHistory.Night?) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(verbatim: dateLabel(date))
                Spacer()
                if let night { duration(night.minutes) } else { sleepText("sleep.missing") }
            }
            if let night {
                Text("sleep.timeRange \(night.bedtime) \(night.wakeTime)", tableName: "SleepHistory")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func duration(_ minutes: Int) -> Text {
        Text("sleep.duration \(minutes / 60) \(minutes % 60)", tableName: "SleepHistory")
    }

    private func dateLabel(_ date: String) -> String {
        let parser = DateFormatter()
        parser.calendar = Calendar(identifier: .gregorian)
        parser.locale = Locale(identifier: "en_US_POSIX")
        parser.timeZone = .current
        parser.dateFormat = "yyyy-MM-dd"
        guard let parsed = parser.date(from: date) else { return date }
        return parsed.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).locale(locale))
    }

    private func load() async {
        let requested = day
        failed = false
        do {
            let result = try await ClubAPI(server: session.server).sleepHistory(through: requested, session: session)
            guard !Task.isCancelled, account.sessionID == sessionID, requested == day else { return }
            history = result
        } catch {
            guard !Task.isCancelled, account.sessionID == sessionID, requested == day else { return }
            if error as? ClubError == .http(401) { try? account.expire(sessionID) }
            failed = true
        }
    }
}

private func sleepText(_ key: LocalizedStringKey) -> Text {
    Text(key, tableName: "SleepHistory")
}
