import Charts
import SwiftUI
import TalosCore

@MainActor
struct TrainingLoadView: View {
    private struct Request: Equatable {
        let session: UUID
        let day: String
        let revision: Int
    }

    @Environment(ClubAccount.self) private var account
    @Environment(\.locale) private var locale
    @State private var date = Date()
    @State private var revision = 0
    @State private var load: (Request, TrainingLoad)?
    @State private var sessions: (Request, [TrainingLoadSession])?
    @State private var loadFailure: Request?
    @State private var sessionFailure: Request?

    private var request: Request { Request(session: account.sessionID, day: talosDay(date), revision: revision) }

    var body: some View {
        let selected = request
        List {
            if account.session?.user.role == "athlete" {
                DatePicker(selection: $date, in: Date().addingTimeInterval(-719 * 86_400)...Date(), displayedComponents: .date) {
                    trainingLoadText("load.date")
                }
                .accessibilityIdentifier("training-load-date")
                sectionForSessions(selected)
                if let (shown, value) = load, shown == selected {
                    chart(value)
                    totals(value)
                } else if loadFailure == selected {
                    failure("load.chartFailed")
                } else {
                    ProgressView { trainingLoadText("load.loadingChart") }
                }
            } else {
                trainingLoadText("load.athleteRequired")
            }
        }
        .navigationTitle(trainingLoadText("load.title"))
        .navigationBarTitleDisplayMode(.inline)
        .privacySensitive()
        .task(id: selected) { await fetchLoad(selected) }
        .task(id: selected) { await fetchSessions(selected) }
    }

    private func sectionForSessions(_ selected: Request) -> some View {
        Section {
            if let (shown, rows) = sessions, shown == selected {
                if rows.isEmpty { trainingLoadText("load.noSessions").foregroundStyle(.secondary) }
                ForEach(rows) { row in
                    VStack(alignment: .leading, spacing: 4) {
                        trainingLoadText(kind(row)).font(.headline)
                        trainingLoadText("load.sessionValue \(row.minutes) \(row.rpe) \(row.load)")
                            .font(.subheadline.monospacedDigit())
                        if row.source == "checkin" {
                            trainingLoadText("load.fromCheckIn").font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
            } else if sessionFailure == selected {
                failure("load.sessionsFailed")
            } else {
                ProgressView { trainingLoadText("load.loadingSessions") }
            }
        } header: { trainingLoadText("load.sessions") }
    }

    private func chart(_ value: TrainingLoad) -> some View {
        Section {
            trainingLoadText("load.coverage \(value.loggedDays) \(value.daily.count)")
                .accessibilityIdentifier("training-load-coverage")
            if value.loggedDays > 0 {
                Chart(Array(value.daily.enumerated()), id: \.element.id) { index, sample in
                    if let load = sample.loggedLoad {
                        if load == 0 {
                            PointMark(x: .value("Day", index), y: .value("Load", load))
                        } else {
                            BarMark(x: .value("Day", index), y: .value("Load", load))
                        }
                    }
                }
                .chartXScale(domain: -1...28)
                .chartXAxis(.hidden)
                .frame(height: 150)
                .accessibilityHidden(true)
                HStack {
                    if let first = value.daily.first { Text(verbatim: athleteHistoryDate(first.day, locale: locale)) }
                    Spacer()
                    Text(verbatim: athleteHistoryDate(value.day, locale: locale))
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            } else {
                trainingLoadText("load.empty").foregroundStyle(.secondary)
            }
            DisclosureGroup {
                ForEach(Array(value.daily.reversed())) { day in
                    LabeledContent {
                        if let load = day.loggedLoad {
                            reading(load)
                        } else {
                            trainingLoadText("load.unlogged").foregroundStyle(.secondary)
                        }
                    } label: { Text(verbatim: athleteHistoryDate(day.day, locale: locale)) }
                }
            } label: { trainingLoadText("load.dailyValues") }
        } header: { trainingLoadText("load.chart") }
    }

    private func totals(_ value: TrainingLoad) -> some View {
        Section {
            summary("load.week", value.lastWeekLoad)
            summary("load.usual", value.usualWeeklyLoad)
            summary("load.monotony", value.latestCompleteWeek?.monotony)
            summary("load.strain", value.latestCompleteWeek?.strain)
            LabeledContent {
                if value.consecutiveDays < 28 {
                    trainingLoadText("load.learning \(value.consecutiveDays)").foregroundStyle(.secondary)
                } else {
                    reading(value.recentToUsualRatio)
                }
            } label: { trainingLoadText("load.ratio") }
        } header: {
            trainingLoadText("load.totals")
        } footer: {
            trainingLoadText("load.method")
        }
    }

    private func summary(_ key: LocalizedStringKey, _ value: Double?) -> some View {
        LabeledContent { reading(value) } label: { trainingLoadText(key) }
    }

    private func reading(_ value: Double?) -> Text {
        guard let value else { return Text("—") }
        return Text(value, format: .number.precision(.fractionLength(0...2)).locale(locale)).monospacedDigit()
    }

    private func failure(_ key: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            trainingLoadText(key)
            Button { revision += 1 } label: { trainingLoadText("load.retry") }
        }
    }

    private func kind(_ row: TrainingLoadSession) -> LocalizedStringKey {
        if row.minutes == 0, row.rpe == 0 { return "load.rest" }
        switch row.kind {
        case "practice": return "load.practice"
        case "gym": return "load.gym"
        case "match": return "load.match"
        case "conditioning": return "load.conditioning"
        default: return "load.other"
        }
    }

    private func fetchLoad(_ selected: Request) async {
        guard request == selected, let session = account.session, session.user.role == "athlete" else { return }
        loadFailure = nil
        do {
            let value = try await ClubAPI(server: session.server).athleteTrainingLoad(day: selected.day, session: session)
            if !Task.isCancelled, request == selected { load = (selected, value) }
        } catch {
            guard !Task.isCancelled, request == selected else { return }
            if error as? ClubError == .http(401) { try? account.expire(selected.session) }
            else { loadFailure = selected }
        }
    }

    private func fetchSessions(_ selected: Request) async {
        guard request == selected, let session = account.session, session.user.role == "athlete" else { return }
        sessionFailure = nil
        do {
            let rows = try await ClubAPI(server: session.server).trainingLoadSessions(day: selected.day, session: session)
            if !Task.isCancelled, request == selected { sessions = (selected, rows) }
        } catch {
            guard !Task.isCancelled, request == selected else { return }
            if error as? ClubError == .http(401) { try? account.expire(selected.session) }
            else { sessionFailure = selected }
        }
    }
}

func trainingLoadText(_ key: LocalizedStringKey) -> Text { Text(key, tableName: "TrainingLoad") }
