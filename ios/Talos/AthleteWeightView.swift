import Charts
import Combine
import SwiftUI
import TalosCore

@MainActor
struct AthleteWeightView: View {
    @Environment(ClubAccount.self) private var account

    var body: some View {
        Group {
            if let session = account.session, session.user.role == "athlete" {
                HealthPublisherScope(owner: session.owner) { publisherID in
                    AthleteWeightScreen(session: session, owner: account.sessionID, publisherID: publisherID)
                }
                .id(account.sessionID)
            }
        }
        .navigationTitle(athleteWeightText("athleteWeight.title"))
        .navigationBarTitleDisplayMode(.inline)
        .privacySensitive()
    }
}

@MainActor
private struct AthleteWeightScreen: View {
    private struct Request: Equatable {
        let window: AthleteWeightHistory.Window
        let revision: Int
    }

    private struct Editor: Identifiable {
        let id = UUID()
        let date: Date
        let reading: HealthReading<Double>
    }

    let session: ClubSession
    let owner: UUID
    let publisherID: String?

    @Environment(ClubAccount.self) private var account
    @Environment(\.locale) private var locale
    @Environment(\.scenePhase) private var scenePhase
    @State private var reader = HealthKitReader()
    @State private var today = Date.now
    @State private var selectedDate: Date?
    @State private var period = AthleteWeightHistory.Period.month
    @State private var revision = 0
    @State private var activeLoad: UUID?
    @State private var fetched: (request: Request, history: AthleteWeightHistory)?
    @State private var failed: Request?
    @State private var editor: Editor?
    @State private var confirmsHealthRead = false
    @State private var healthRequest: UUID?
    @State private var healthIssue: LocalizedStringKey?

    private var request: Request {
        Request(window: .init(through: selectedDate ?? today, period: period), revision: revision)
    }

    private var history: AthleteWeightHistory? {
        guard account.sessionID == owner, fetched?.request.window == request.window else { return nil }
        return fetched?.history
    }

    var body: some View {
        let expected = request
        List {
            Section {
                NavigationLink {
                    manualEditor(on: manualDate(selectedDate ?? today))
                } label: { athleteWeightText("athleteWeight.add") }
                    .disabled(healthRequest != nil)
                    .accessibilityIdentifier("athlete-weight-add")
            }

            Section {
                DatePicker(selection: endDate, in: ...today, displayedComponents: .date) {
                    athleteWeightText("athleteWeight.through")
                }
                Picker(selection: $period) {
                    ForEach(AthleteWeightHistory.Period.allCases) { period in
                        athleteWeightText("athleteWeight.days \(period.rawValue)").tag(period)
                    }
                } label: { athleteWeightText("athleteWeight.period") }
                .pickerStyle(.segmented)
                if selectedDate != nil {
                    Button { selectedDate = nil } label: { athleteWeightText("athleteWeight.backToday") }
                }
            }

            Section {
                if reader.isAvailable {
                    Button { confirmsHealthRead = true } label: { athleteWeightText("athleteWeight.reviewHealth") }
                        .disabled(healthRequest != nil)
                }
                if healthRequest != nil { ProgressView { athleteWeightText("athleteWeight.healthReading") } }
                if let healthIssue { athleteWeightText(healthIssue).foregroundStyle(.secondary) }
            }

            if failed == expected {
                Section {
                    athleteWeightText("athleteWeight.loadFailed").foregroundStyle(.secondary)
                    Button { revision += 1 } label: { Text("common.retry") }
                }
            }
            if let history {
                if history.weights.isEmpty && history.trend.isEmpty {
                    athleteWeightText("athleteWeight.empty").foregroundStyle(.secondary)
                } else {
                    plot(history)
                    entries(history)
                }
            } else if failed != expected {
                ProgressView { athleteWeightText("athleteWeight.loading") }
            }
        }
        .task(id: expected) { await load(expected) }
        .refreshable {
            guard account.sessionID == owner else { return }
            today = .now
            await load(request)
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in today = .now }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                today = .now
                revision += 1
            } else if phase == .background {
                confirmsHealthRead = false
                healthRequest = nil
                editor = nil
            }
        }
        .alert(athleteWeightText("athleteWeight.linkHealth"), isPresented: $confirmsHealthRead) {
            Button { healthIssue = nil; healthRequest = UUID() } label: { athleteWeightText("athleteWeight.continue") }
            Button("common.cancel", role: .cancel) {}
        } message: { athleteWeightText("athleteWeight.healthConsent") }
        .task(id: healthRequest) {
            if let healthRequest { await readHealth(healthRequest) }
        }
        .sheet(item: $editor) { draft in
            if account.sessionID == owner {
                NavigationStack {
                    HealthWeightView(reading: draft.reading, date: draft.date, recordedWeights: history?.knownWeights ?? [:]) {
                        revision += 1
                    }
                }
                .privacySensitive()
            }
        }
    }

    private var endDate: Binding<Date> {
        Binding(get: { selectedDate ?? today }, set: { selectedDate = talosDay($0) == talosDay(today) ? nil : $0 })
    }

    private func plot(_ history: AthleteWeightHistory) -> some View {
        let days = Array(Set(history.weights.map(\.day) + history.trend.map(\.day))).sorted()
        let ticks = Set([0, days.count / 2, days.count - 1]).sorted().compactMap { index in
            days.indices.contains(index) ? AthleteWeightHistory.date(days[index]) : nil
        }
        return Section {
            if let estimate = history.trend.last?.trendKg {
                LabeledContent {
                    kg(estimate).monospacedDigit()
                } label: { athleteWeightText("athleteWeight.latestTrend") }
            }
            Chart {
                ForEach(history.trend) { point in
                    if let day = AthleteWeightHistory.date(point.day) {
                        LineMark(x: .value("Day", day), y: .value("kg", point.trendKg))
                            .lineStyle(StrokeStyle(lineWidth: 3))
                    }
                }
                ForEach(history.weights) { reading in
                    if let day = AthleteWeightHistory.date(reading.day) {
                        PointMark(x: .value("Day", day), y: .value("kg", reading.kg))
                            .foregroundStyle(Color.secondary)
                    }
                }
            }
            .chartYScale(domain: .automatic(includesZero: false))
            .chartXAxis {
                AxisMarks(values: ticks) { tick in
                    AxisGridLine()
                    AxisValueLabel {
                        if let day = tick.as(Date.self) { Text(day, format: historyDayStyle) }
                    }
                }
            }
            .frame(height: 145)
            .accessibilityHidden(true)
        } header: {
            athleteWeightText("athleteWeight.trend")
        } footer: {
            athleteWeightText("athleteWeight.legend")
        }
    }

    private func entries(_ history: AthleteWeightHistory) -> some View {
        Section {
            if history.weights.isEmpty { athleteWeightText("athleteWeight.noEntries").foregroundStyle(.secondary) }
            ForEach(history.weights.reversed()) { reading in
                if let date = AthleteWeightHistory.date(reading.day, timeZone: .current),
                   AthleteWeightHistory.editableDates(now: today).contains(date) {
                    NavigationLink {
                        manualEditor(on: date)
                    } label: { readingRow(reading) }
                        .disabled(healthRequest != nil)
                        .accessibilityHint(athleteWeightText("athleteWeight.editHint"))
                } else {
                    readingRow(reading)
                }
            }
        } header: { athleteWeightText("athleteWeight.history") }
    }

    private func readingRow(_ reading: AthleteWeightHistory.Reading) -> some View {
        LabeledContent {
            VStack(alignment: .trailing) {
                kg(reading.kg).monospacedDigit()
                if let trend = reading.trendKg {
                    let value = trend.formatted(.number.precision(.fractionLength(1)).locale(locale))
                    athleteWeightText("athleteWeight.trendReading \(value)").font(.footnote).foregroundStyle(.secondary)
                }
            }
        } label: {
            if let date = AthleteWeightHistory.date(reading.day) { Text(date, format: historyDayStyle) }
        }
        .accessibilityElement(children: .combine)
    }

    private var historyDayStyle: Date.FormatStyle {
        Date.FormatStyle(date: .abbreviated, time: .omitted, locale: locale,
                         calendar: Calendar(identifier: .gregorian), timeZone: .gmt)
    }

    private func kg(_ value: Double) -> Text {
        athleteWeightText("athleteWeight.kg \(value.formatted(.number.precision(.fractionLength(0...2)).locale(locale)))")
    }

    private func manualDate(_ date: Date) -> Date {
        AthleteWeightHistory.editableDates(now: today).contains(date) ? date : today
    }

    @ViewBuilder
    private func manualEditor(on date: Date) -> some View {
        if account.sessionID == owner {
            HealthWeightView(date: date, recordedWeights: history?.knownWeights ?? [:]) {
                if account.sessionID == owner { revision += 1 }
            }
            .privacySensitive()
        }
    }

    private var currentPublisher: Bool {
        HealthPublisherPreference.selection(owner: session.owner)?.identifier == publisherID
    }

    private func readHealth(_ id: UUID) async {
        guard currentPublisher, owner == account.sessionID, healthRequest == id else { return }
        defer { if healthRequest == id { healthRequest = nil } }
        do {
            try await reader.requestWeightAccess()
            try Task.checkCancellation()
            guard currentPublisher, owner == account.sessionID, healthRequest == id, scenePhase != .background else { return }
            let reading = try await reader.weightToday(publisherID: publisherID)
            guard !Task.isCancelled, currentPublisher, owner == account.sessionID, healthRequest == id, scenePhase == .active else { return }
            if let reading { editor = Editor(date: reading.date, reading: reading) }
            else { healthIssue = "athleteWeight.healthEmpty" }
        } catch {
            guard !Task.isCancelled, currentPublisher, owner == account.sessionID, healthRequest == id else { return }
            healthIssue = "athleteWeight.healthFailed"
        }
    }

    private func load(_ expected: Request) async {
        guard account.sessionID == owner, request == expected else { return }
        let id = UUID()
        activeLoad = id
        failed = nil
        defer { if activeLoad == id { activeLoad = nil } }
        do {
            let response = try await ClubAPI(server: session.server).athleteWeightHistory(expected.window, session: session)
            guard !Task.isCancelled, owner == account.sessionID, request == expected, activeLoad == id else { return }
            fetched = (expected, response)
        } catch {
            guard !Task.isCancelled, owner == account.sessionID, request == expected, activeLoad == id else { return }
            if error as? ClubError == .http(401) { try? account.expire(owner) }
            failed = expected
        }
    }
}

func athleteWeightText(_ key: LocalizedStringKey) -> Text { Text(key, tableName: "AthleteWeight") }
