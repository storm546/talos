import CryptoKit
import SwiftUI
import TalosCore
import UIKit

@MainActor
struct WeekOverviewView: View {
    @Environment(ClubAccount.self) private var account

    var body: some View {
        Group {
            if let session = account.session, session.user.role == "athlete" {
                WeekOverviewContent(session: session, sessionID: account.sessionID)
                    .id(account.sessionID)
            } else {
                List { weekText("week.athleteRequired") }
            }
        }
        .navigationTitle(weekText("week.title"))
        .navigationBarTitleDisplayMode(.inline)
        .privacySensitive()
    }
}

@MainActor
private struct WeekOverviewContent: View {
    private struct Request: Equatable {
        let range: WeekRange
        let language: String
        let revision: Int
    }

    private struct Snapshot {
        let request: Request
        let overview: WeekOverview
    }

    let session: ClubSession
    let sessionID: UUID

    @Environment(ClubAccount.self) private var account
    @Environment(\.locale) private var locale
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage private var savedWeek: String
    @State private var now = Date()
    @State private var revision = 0
    @State private var snapshot: Snapshot?
    @State private var failure: Request?
    @State private var summaryUnavailable: Request?
    @State private var editedReflection: WorkoutReflection?

    init(session: ClubSession, sessionID: UUID) {
        self.session = session
        self.sessionID = sessionID
        let owner = SHA256.hash(data: Data(session.owner.utf8)).map { String(format: "%02x", $0) }.joined()
        // Store only the athlete's selected calendar week. Reports stay in memory.
        _savedWeek = AppStorage(wrappedValue: "", "week.selection.\(owner)")
    }

    private var current: WeekRange { .current(at: now) }
    private var range: WeekRange {
        guard let saved = WeekRange(id: savedWeek), current.contains(saved) else { return current }
        return saved
    }
    private var request: Request {
        Request(range: range, language: locale.language.languageCode?.identifier == "bg" ? "bg" : "en",
                revision: revision)
    }

    var body: some View {
        let selected = request
        List {
            dateNavigation(selected.range)
            WorkoutReflectionHistorySection(range: selected.range, session: session, sessionID: sessionID,
                                            edited: $editedReflection)
            if failure == selected {
                Section {
                    weekText("week.loadFailed")
                    Button { revision += 1 } label: { weekText("week.retry") }
                        .accessibilityIdentifier("week-retry")
                }
            }
            if let snapshot, snapshot.request.range == selected.range, snapshot.request.language == selected.language,
               account.sessionID == sessionID {
                overview(snapshot.overview, unavailable: summaryUnavailable == selected)
            } else if failure != selected {
                ProgressView { weekText("week.loading") }
            }
        }
        .task(id: selected) { await load(selected) }
        .workoutReflectionEditor($editedReflection, sessionID: sessionID)
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { now = Date() }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
            now = Date()
        }
    }

    private func dateNavigation(_ week: WeekRange) -> some View {
        Section {
            WeeklyWorkoutRatingsView(range: week, session: session, sessionID: sessionID) {
                Text(verbatim: dateLabel(week))
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("week-date-range")
            }
            ViewThatFits(in: .horizontal) {
                HStack {
                    weekButton("week.previous", icon: "chevron.left", id: "week-prev", destination: week.shifted(by: -1))
                    Spacer(minLength: 12)
                    weekButton("week.next", icon: "chevron.right", id: "week-next", destination: week.shifted(by: 1))
                }
                VStack(alignment: .leading) {
                    weekButton("week.previous", icon: "chevron.left", id: "week-prev", destination: week.shifted(by: -1))
                    weekButton("week.next", icon: "chevron.right", id: "week-next", destination: week.shifted(by: 1))
                }
            }
        }
    }

    private func weekButton(_ title: LocalizedStringKey, icon: String, id: String, destination: WeekRange) -> some View {
        Button {
            savedWeek = destination.id
        } label: {
            Label { weekText(title) } icon: { Image(systemName: icon) }
                .frame(minHeight: 44)
        }
        .buttonStyle(.borderless)
        .disabled(!current.contains(destination))
        .accessibilityIdentifier(id)
    }

    @ViewBuilder private func overview(_ report: WeekOverview, unavailable: Bool) -> some View {
        if !report.hasActivity { weekText("week.empty").foregroundStyle(.secondary) }
        reportSummary(report.summary, unavailable: unavailable)
        consistency(report.consistency)
        training(report.training)
        records(report.records)
        checkins(report.checkins, readiness: report.readiness)
        nutrition(report.nutrition, weight: report.weight)
    }

    @ViewBuilder private func reportSummary(_ summary: WeekOverview.Summary, unavailable: Bool) -> some View {
        if summary != .absent || unavailable {
            Section {
                if unavailable {
                    weekText("week.reportUnavailable")
                    Button { revision += 1 } label: { weekText("week.retryReport") }
                } else {
                    switch summary {
                    case .ready(let text):
                        Text(verbatim: text)
                        weekText("week.reportSource").font(.footnote).foregroundStyle(.secondary)
                    case .pending:
                        ProgressView { weekText("week.reportPending") }
                    case .absent:
                        EmptyView()
                    }
                }
            } header: { weekText("week.report") }
        }
    }

    private func consistency(_ value: WeekOverview.Consistency?) -> some View {
        Section {
            if let streak = value?.streak {
                reading("week.streak", Text(streak.weeks, format: .number.locale(locale)))
                reading("week.streakGoal", weekText("week.of \(streak.done) \(streak.target)"))
            }
            habit("week.habitCheckIn", value: value?.checkin)
            habit("week.habitTraining", value: value?.training)
        } header: { weekText("week.consistency") }
    }

    private func habit(_ title: LocalizedStringKey, value: WeekOverview.Consistency.Habit?) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if let value {
                let fraction = Double(value.percent) / 100
                reading(title, Text(fraction, format: .percent.precision(.fractionLength(0)).locale(locale)))
                ProgressView(value: min(max(fraction, 0), 1)).accessibilityHidden(true)
                weekText("week.habitDays \(value.done) \(value.days)")
                    .font(.footnote).foregroundStyle(.secondary)
            } else {
                weekText(title)
                weekText("week.learning").font(.footnote).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func training(_ value: WeekOverview.Training) -> some View {
        Section {
            reading("week.trainingDays", weekText("week.of \(value.days) \(7)"))
                .accessibilityIdentifier("week-training-days")
            reading("week.sessions", Text(value.sessions, format: .number.locale(locale)))
            reading("week.minutes", Text(value.minutes, format: .number.locale(locale)))
            reading("week.load", weekText("week.au \(number(value.load))"))
            reading("week.previousLoad", weekText("week.au \(number(value.loadPreviousWeek))"))
            reading("week.sets", Text(value.sets, format: .number.locale(locale)))
            reading("week.volume", weekText("week.kg \(number(value.volumeKg))"))
        } header: { weekText("week.training") }

        if !value.topExercises.isEmpty {
            Section {
                ForEach(Array(value.topExercises.enumerated()), id: \.offset) { _, item in
                    VStack(alignment: .leading, spacing: 3) {
                        if let name = item.exercise, !name.isEmpty { Text(verbatim: name) }
                        else { weekText("week.exercise") }
                        weekText("week.exerciseTotals \(item.sets) \(number(item.volumeKg))")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                }
            } header: { weekText("week.mostTrained") }
        }
    }

    private func records(_ records: [WeekOverview.Record]) -> some View {
        Section {
            if records.isEmpty { weekText("week.noRecords").foregroundStyle(.secondary) }
            ForEach(Array(records.enumerated()), id: \.offset) { _, record in
                LabeledContent {
                    recordValue(record).monospacedDigit()
                } label: {
                    recordTitle(record)
                }
            }
        } header: { weekText("week.records") }
    }

    private func checkins(_ value: WeekOverview.Checkins, readiness: WeekOverview.Readiness) -> some View {
        Section {
            reading("week.checkinDays", weekText("week.of \(value.days) \(7)"))
            let wellbeing = value.wellbeingAvg.map { ($0 / 5).formatted(.number.precision(.fractionLength(1)).locale(locale)) }
            reading("week.wellbeing", wellbeing.map { weekText("week.wellbeingScore \($0)") } ?? Text("—"))
            if readiness.good > 0 { readinessCount("readiness.good", readiness.good) }
            if readiness.normal > 0 { readinessCount("readiness.normal", readiness.normal) }
            if readiness.takeCare > 0 { readinessCount("readiness.takeCare", readiness.takeCare) }
            if readiness.stillLearning > 0 { readinessCount("readiness.learning", readiness.stillLearning) }
        } header: { weekText("week.checkins") }
    }

    private func nutrition(_ value: WeekOverview.Nutrition, weight: WeekOverview.Weight) -> some View {
        Section {
            reading("week.foodDays", weekText("week.of \(value.daysLogged) \(7)"))
            reading("week.energy", amount(value.kcalAvg, target: value.kcalTarget, unit: "week.kcal"))
            reading("week.protein", amount(value.proteinAvg, target: value.proteinTarget, unit: "week.grams"))
            if let start = weight.startTrend, let end = weight.endTrend {
                reading("week.weight", weekText("week.weightChange \(number(start)) \(number(end))"))
            } else if let end = weight.endTrend {
                reading("week.weight", weekText("week.kg \(number(end))"))
            } else {
                reading("week.weight", Text("—"))
            }
        } header: { weekText("week.food") }
    }

    private func reading(_ title: LocalizedStringKey, _ value: Text) -> some View {
        LabeledContent { value.monospacedDigit() } label: { weekText(title) }
    }

    private func readinessCount(_ title: LocalizedStringKey, _ count: Int) -> some View {
        LabeledContent { Text(count, format: .number.locale(locale)).monospacedDigit() } label: { Text(title) }
    }

    private func recordTitle(_ record: WeekOverview.Record) -> Text {
        switch record.measure {
        case "jump_height": weekText("week.jumpHeight")
        case "flight_time": weekText("week.flightTime")
        case "balance_stance": weekText("week.balance")
        case "sprint_time": weekText("week.sprint")
        case "agility_time": weekText("week.agility")
        default:
            if let name = [request.language == "bg" ? record.nameBg : record.nameEn, record.exercise]
                .compactMap({ $0 }).first(where: { !$0.isEmpty }) {
                Text(verbatim: name)
            } else {
                weekText("week.record")
            }
        }
    }

    private func recordValue(_ record: WeekOverview.Record) -> Text {
        let value = number(record.value)
        switch record.measure {
        case "form_hold", "balance_stance", "sprint_time", "agility_time":
            return weekText("week.seconds \(number(record.value / 1_000))")
        case "heaviest_set":
            if let reps = record.reps { return weekText("week.heaviestSet \(value) \(reps)") }
        default: break
        }
        switch record.unit {
        case "kg": return weekText("week.kg \(value)")
        case "cm": return weekText("week.cm \(value)")
        case "ms": return weekText("week.ms \(value)")
        case "reps": return weekText("week.reps \(value)")
        default: return Text(verbatim: "\(value) \(record.unit)")
        }
    }

    private func amount(_ value: Double?, target: Double?, unit: LocalizedStringKey) -> Text {
        guard let value else { return Text("—") }
        if let target { return weekText("week.amountOf \(number(value)) \(number(target)) \(weekText(unit))") }
        return weekText("week.amount \(number(value)) \(weekText(unit))")
    }

    private func number(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...2)).locale(locale))
    }

    private func dateLabel(_ week: WeekRange) -> String {
        let formatter = DateIntervalFormatter()
        formatter.locale = locale
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = .gmt
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        return formatter.string(from: week.monday, to: week.sunday)
    }

    private func isCurrent(_ selected: Request) -> Bool {
        !Task.isCancelled && account.sessionID == sessionID && selected == request
    }

    private func load(_ selected: Request) async {
        guard isCurrent(selected) else { return }
        let retryingReport = summaryUnavailable?.range == selected.range && summaryUnavailable?.language == selected.language
        failure = nil
        let api = ClubAPI(server: session.server)
        do {
            let report = try await api.weekOverview(selected.range, language: selected.language, session: session)
            guard isCurrent(selected) else { return }
            snapshot = Snapshot(request: selected, overview: report)
            summaryUnavailable = retryingReport && report.summary == .absent ? selected : nil
            if report.summary == .pending { await pollSummary(selected, api: api) }
        } catch {
            guard isCurrent(selected) else { return }
            if error as? ClubError == .http(401) { try? account.expire(sessionID) }
            else { failure = selected }
        }
    }

    private func pollSummary(_ selected: Request, api: ClubAPI) async {
        let clock = ContinuousClock()
        let deadline = clock.now + .seconds(120)
        while clock.now < deadline {
            do { try await Task.sleep(for: .seconds(4)) } catch { return }
            guard isCurrent(selected) else { return }
            guard clock.now < deadline else { break }
            do {
                let report = try await api.weekOverview(selected.range, language: selected.language, session: session)
                guard isCurrent(selected) else { return }
                snapshot = Snapshot(request: selected, overview: report)
                if report.summary == .absent { summaryUnavailable = selected }
                if report.summary != .pending { return }
            } catch {
                guard isCurrent(selected) else { return }
                if error as? ClubError == .http(401) {
                    try? account.expire(sessionID)
                    return
                }
            }
        }
        if isCurrent(selected) { summaryUnavailable = selected }
    }
}

private func weekText(_ key: LocalizedStringKey) -> Text {
    Text(key, tableName: "WeekOverview")
}
