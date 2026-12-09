import SwiftUI
import TalosCore
import UIKit

struct TodayView: View {
    let requestSignIn: () -> Void

    private struct Destination: Hashable {
        let action: TodayPrimaryAction
        let day: String
        let sessionID: UUID
    }

    private struct RestLog: Hashable {
        let day: String
        let sessionID: UUID
    }

    private struct DisplayedSnapshot {
        let scope: TodaySnapshot.Scope
        let version: UUID
        let session: UUID
        let summary: TodaySummary
        let savedAt: Date
        let fromCache: Bool
    }

    @Environment(ClubAccount.self) private var account
    @Environment(\.locale) private var locale
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.scenePhase) private var scenePhase
    @State private var date = Date()
    @State private var displayed: DisplayedSnapshot?
    @State private var loadID = UUID()
    @State private var error = false
    @State private var loading = false
    @State private var revision = 0

    @State private var healthRefresh = 0

    private var day: String { talosDay(date) }
    private var language: String { locale.language.languageCode?.identifier == "bg" ? "bg" : "en" }
    private var scope: TodaySnapshot.Scope? {
        TodaySnapshot.Scope(session: account.session, day: day, language: language)
    }
    private var request: String { "\(day):\(language):\(revision):\(TodayOfflineCache.snapshot.version)" }

    private var current: DisplayedSnapshot? {
        guard let displayed, displayed.scope == scope, displayed.session == account.sessionID,
              displayed.version == TodayOfflineCache.snapshot.version else { return nil }
        return displayed
    }

    private var summary: TodaySummary? { current?.summary }

    var body: some View {
        Group {
            if let session = account.session, session.user.role == "athlete" {
                let hasDraft = StrengthWorkoutStore.journal.hasDraft(for: session)
                let action = summary?.primaryAction(hasDraft: hasDraft) ?? (hasDraft ? .resumeWorkout : .checkIn)
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        Text(date.formatted(.dateTime.weekday(.wide).day().month().locale(locale)))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        if let current { freshness(current) }
                        if let readiness = summary?.readiness {
                            readinessPanel(readiness)
                        }
                        if error {
                            if summary == nil { Label("today.error", systemImage: "exclamationmark.circle") }
                            Button("common.retry") { revision += 1 }
                        }
                        if loading && summary == nil { ProgressView() }
                        NavigationLink(value: Destination(action: action, day: day, sessionID: account.sessionID)) {
                            primaryLabel(action).padding(.vertical, 6)
                        }
                        .buttonStyle(SignalButtonStyle())
                        .accessibilityIdentifier("today-primary-action")

                        if action == .viewRest, let training = summary?.training, training.loggedLoad == nil {
                            NavigationLink(value: RestLog(day: day, sessionID: account.sessionID)) {
                                Label("today.logRest", systemImage: "plus.circle")
                            }
                            .accessibilityIdentifier("today-log-rest")
                        }
                        if action != .checkIn {
                            NavigationLink(value: Destination(action: .checkIn, day: day, sessionID: account.sessionID)) {
                                Label(summary?.checkin?.done == true ? "today.editCheckIn" : "today.checkIn",
                                      systemImage: "list.bullet.clipboard")
                            }
                            .accessibilityIdentifier("today-check-in")
                        }

                        NavigationLink {
                            ReadinessJumpView { revision += 1 }
                        } label: {
                            Label {
                                readinessJumpText("readinessJump.title")
                            } icon: {
                                Image(systemName: "figure.jumprope")
                            }
                        }
                        .accessibilityIdentifier("today-readiness-jump")
                        NavigationLink { AthleteFeedbackView() } label: {
                            Label {
                                VStack(alignment: .leading, spacing: 3) {
                                    feedbackText("feedback.title")
                                    if let unread = summary?.unread, unread > 0 {
                                        Text("today.unreadFeedback \(unread)").font(.footnote).foregroundStyle(.secondary)
                                    }
                                }
                            } icon: { Image(systemName: "bubble.left.and.bubble.right") }
                        }
                        .accessibilityIdentifier("today-athlete-feedback")

                        if let next = summary?.nextSession, next.id > 0,
                           let start = next.start, start >= Date() {
                            NavigationLink {
                                ClubTestSessionsView()
                            } label: {
                                nextTestLabel(next, startsAt: start)
                            }
                            .accessibilityIdentifier("today-next-club-test")
                            .privacySensitive()
                        }

                        NavigationLink {
                            WeekOverviewView()
                        } label: {
                            Label {
                                Text("week.title", tableName: "WeekOverview")
                            } icon: {
                                Image(systemName: "calendar")
                            }
                        }
                        .accessibilityIdentifier("today-week-overview")
                        NavigationLink {
                            SleepHistoryView()
                        } label: {
                            Label {
                                Text("sleep.title", tableName: "SleepHistory")
                            } icon: {
                                Image(systemName: "bed.double")
                            }
                        }
                        .accessibilityIdentifier("today-sleep-history")
                        NavigationLink {
                            StrengthWorkoutView()
                        } label: {
                            Label {
                                Text("dayPlan.title", tableName: "DayPlan")
                            } icon: { Image(systemName: "dumbbell") }
                        }
                        .accessibilityIdentifier("today-day-plan")
                        if let scope {
                            TodayBriefingView(session: session, scope: scope)
                                .id("\(account.sessionID):\(request):\(healthRefresh)")
                        }
                        AssistantLink(prompt: "assistant.todayDraft")

                        if session.showsHealthSteps == true, scenePhase == .active {
                            TodaySteps(refresh: healthRefresh).id(day)
                        }
                        if session.showsHealthWorkoutSuggestions == true, scenePhase == .active {
                            TodayWorkoutSuggestions(day: day, refresh: healthRefresh).id(day)
                        }

                        if let summary {
                            measurements(summary)
                            if let figure = summary.figure {
                                TodayMuscleFigureView(figure: figure, nutrition: summary.nutrition)
                            }
                            TodayMetricsView(summary: summary, requestSignIn: requestSignIn)
                            ForEach(Array(summary.findings.enumerated()), id: \.offset) { _, finding in
                                DisclosureGroup {
                                    Text(finding.text)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .padding(.top, 6)
                                } label: {
                                    Text(finding.title)
                                }
                            }
                        }
                    }
                    .frame(maxWidth: 640)
                    .padding(20)
                    .frame(maxWidth: .infinity)
                }
                .refreshable { date = Date(); healthRefresh += 1; await load(request) }
                .task(id: request) { await load(request) }
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active { date = Date(); revision += 1 }
                }
                .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
                    date = Date()
                }
            } else {
                List {
                    Section {
                        NavigationLink {
                            ToolkitView()
                        } label: {
                            Label("training.toolkit", systemImage: "function")
                        }
                        if let session = account.session, let web = URL(string: "/", relativeTo: session.server) {
                            Link(destination: web) {
                                Label("today.dashboard", systemImage: "safari")
                            }
                        } else {
                            Button(action: requestSignIn) {
                                Label("profile.signIn", systemImage: "person.crop.circle")
                            }
                        }
                    }
                }
            }
        }
        .background(colorScheme == .dark ? Color(red: 0.071, green: 0.075, blue: 0.082) :
                        Color(red: 0.906, green: 0.898, blue: 0.878))
        .navigationTitle("tab.today")
        .navigationDestination(for: Destination.self) { selected in
            if selected.sessionID == account.sessionID {
                switch selected.action {
                case .checkIn:
                    CheckInView(day: selected.day) { revision += 1 }
                case .startLighter, .startPlan, .choosePlan:
                    StrengthWorkoutView(launchPlan: selected.day == talosDay())
                case .resumeWorkout, .viewRest, .openWorkouts:
                    StrengthWorkoutView()
                }
            }
        }
        .navigationDestination(for: RestLog.self) { selected in
            if selected.sessionID == account.sessionID {
                TrainingLoadView(offerRestFor: selected.day)
            }
        }
    }

    private func primaryLabel(_ action: TodayPrimaryAction) -> some View {
        let title: LocalizedStringKey
        let icon: String
        switch action {
        case .resumeWorkout: (title, icon) = ("today.resumeWorkout", "play.fill")
        case .viewRest: (title, icon) = ("today.viewRest", "moon")
        case .choosePlan: (title, icon) = ("today.chooseWorkout", "list.bullet")
        case .startLighter: (title, icon) = ("today.startLighter", "dumbbell")
        case .startPlan: (title, icon) = ("today.startPlan", "dumbbell")
        case .checkIn: (title, icon) = ("today.checkIn", "list.bullet.clipboard")
        case .openWorkouts: (title, icon) = ("today.openWorkouts", "dumbbell")
        }
        return Label(title, systemImage: icon)
    }

    private func nextTestLabel(_ test: TodaySummary.NextTest, startsAt: Date) -> some View {
        Label {
            VStack(alignment: .leading, spacing: 3) {
                Text("today.nextTest")
                Text(verbatim: test.title).font(.headline)
                Text(startsAt, format: .dateTime.weekday().day().month().hour().minute().locale(locale))
                switch test.test {
                case "cmj": Text("technique.cmj", tableName: "Technique")
                case "drop_jump": Text("technique.dropJump", tableName: "Technique")
                default: EmptyView()
                }
                if !test.place.isEmpty { Text(verbatim: test.place) }
            }
        } icon: {
            Image(systemName: "calendar.badge.clock")
        }
        .accessibilityElement(children: .combine)
    }

    private func freshness(_ displayed: DisplayedSnapshot) -> some View {
        let time = displayed.savedAt.formatted(.dateTime.hour().minute().locale(locale))
        let text = if error {
            Text("todayCache.offline \(time)", tableName: "TodayCache")
        } else if displayed.fromCache {
            Text("todayCache.saved \(time)", tableName: "TodayCache")
        } else {
            Text("todayCache.updated \(time)", tableName: "TodayCache")
        }
        return text.font(.footnote).foregroundStyle(.secondary)
    }

    private func readinessPanel(_ readiness: TodaySummary.Readiness) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("today.readiness").font(.subheadline)
            Text(readinessTitle(readiness.status))
                .font(.system(.title, design: .monospaced, weight: .bold))
                .accessibilityAddTraits(.isHeader)
            ForEach(readiness.factors) { factor in
                VStack(alignment: .leading, spacing: 3) {
                    LabeledContent {
                        if let value = factor.displayedValue {
                            let amount = value.formatted(.number.precision(.fractionLength(0...1)).locale(locale))
                            Text([amount, unit(factor.unit)].filter { !$0.isEmpty }.joined(separator: " "))
                                .font(.body.monospacedDigit())
                                .foregroundStyle(Color(red: 1, green: 0.83, blue: 0))
                        }
                    } label: { Text(factorTitle(factor.key)) }
                    if let adjustment = factor.adjustment, !adjustment.isEmpty {
                        Text(verbatim: adjustment)
                    } else if let status = factorStatus(factor) {
                        status.font(.footnote)
                    }
                    if let hours = factor.sleep?.hours {
                        Text("today.sleepHours \(hours.formatted(.number.precision(.fractionLength(0...1)).locale(locale)))")
                            .font(.footnote)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
        .foregroundStyle(Color(red: 0.925, green: 0.918, blue: 0.894))
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(red: 0.043, green: 0.047, blue: 0.051), in: RoundedRectangle(cornerRadius: 16))
    }

    private func measurements(_ current: TodaySummary) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if let nutrition = current.nutrition, let kcal = nutrition.eaten.kcal, nutrition.logs > 0 {
                LabeledContent {
                    Text(kcal, format: .number.precision(.fractionLength(0)))
                } label: { Text("today.energy") }
            }
            if let load = current.training?.loggedLoad {
                LabeledContent {
                    Text(load, format: .number)
                } label: { Text("today.load") }
            }
            if let weight = current.weight {
                LabeledContent {
                    Text(weight.kg, format: .number.precision(.fractionLength(1)))
                } label: { Text("today.weight") }
            }
        }
        .monospacedDigit()
    }

    private func readinessTitle(_ status: String) -> LocalizedStringKey {
        switch status {
        case "good": "readiness.good"
        case "normal": "readiness.normal"
        case "take_care": "readiness.takeCare"
        case "still_learning": "readiness.learning"
        default: "readiness.noData"
        }
    }

    private func factorStatus(_ factor: TodaySummary.Readiness.Factor) -> Text? {
        switch factor.state {
        case "better": return Text("today.factor.better")
        case "worse": return Text("today.factor.worse")
        case "usual": return Text("today.factor.usual")
        case "missing": return Text("today.factor.missing")
        case "learning":
            if let count = factor.baseline?.n, let needed = factor.baseline?.needed {
                return Text("today.factor.learning \(count) \(needed)")
            }
            return Text("readiness.learning")
        default: return nil
        }
    }

    private func factorTitle(_ key: String) -> LocalizedStringKey {
        switch key {
        case "adjustment": "today.adjustment"
        case "wellbeing": "today.wellbeing"
        case "resting_hr": "today.restingHeartRate"
        case "hrv": "today.hrv"
        case "jump": "today.jump"
        case "sleep": "checkIn.sleep"
        default: LocalizedStringKey(key)
        }
    }

    private func unit(_ value: String?) -> String {
        switch value {
        case "bpm": language == "bg" ? "уд./мин" : "bpm"
        case "ms", "ln_ms": language == "bg" ? "мс" : "ms"
        case "points", "score": language == "bg" ? "т." : "pts"
        case "cm": language == "bg" ? "см" : "cm"
        default: ""
        }
    }

    private func load(_ expected: String) async {
        guard let session = account.session, let scope, request == expected, !Task.isCancelled else { return }
        let sessionID = account.sessionID
        let cache = TodayOfflineCache.snapshot
        let version = cache.version
        let id = UUID()
        loadID = id
        error = false
        loading = true
        defer { if loadID == id { loading = false } }

        if current == nil, let saved = cache.load(scope), let result = try? saved.summary() {
            displayed = DisplayedSnapshot(scope: scope, version: version, session: sessionID, summary: result,
                                          savedAt: saved.savedAt, fromCache: true)
        }

        do {
            let response = try await ClubAPI(server: session.server).todaySnapshot(scope, session: session)
            guard !Task.isCancelled, account.sessionID == sessionID, request == expected, loadID == id else { return }
            let result = try response.summary()
            try? cache.save(response, version: version)
            displayed = DisplayedSnapshot(scope: scope, version: version, session: sessionID, summary: result,
                                          savedAt: response.savedAt, fromCache: false)
        } catch {
            guard !Task.isCancelled, account.sessionID == sessionID, request == expected, loadID == id else { return }
            if let error = error as? ClubError, [.http(401), .http(403)].contains(error) {
                displayed = nil
                if cache.load(scope) != nil { cache.invalidate(for: session) }
                if error == .http(401) { try? account.expire(sessionID) }
            }
            self.error = true
        }
    }
}

private struct TodaySteps: View {
    let refresh: Int
    @State private var reader = HealthKitReader()
    @State private var count: Int?
    @State private var loading = true
    @State private var failed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            LabeledContent {
                if loading { ProgressView() }
                else if let count { Text(count, format: .number).monospacedDigit() }
            } label: { Text("health.steps", tableName: "Health") }
            if !loading && count == nil {
                Text(failed ? "health.failed" : "health.steps.noReading", tableName: "Health")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .privacySensitive()
        .task(id: refresh) {
            loading = true
            count = nil
            failed = false
            do {
                let value = try await reader.stepsToday()
                try Task.checkCancellation()
                count = value
            } catch {
                guard !Task.isCancelled else { return }
                failed = true
            }
            loading = false
        }
    }
}

struct SignalButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(Color(red: 0.067, green: 0.067, blue: 0.067))
            .padding(.horizontal, 14)
            .frame(minHeight: 44)
            .background(Color(red: 1, green: 0.83, blue: 0), in: RoundedRectangle(cornerRadius: 8))
            .opacity(configuration.isPressed ? 0.8 : 1)
    }
}
