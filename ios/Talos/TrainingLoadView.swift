import Charts
import SwiftUI
import TalosCore

@MainActor
struct TrainingLoadView: View {
    var offerRestFor: String? = nil

    private struct Request: Equatable {
        let session: UUID
        let day: String
        let revision: Int
    }

    private enum Confirm {
        case rest(String), delete(TrainingLoadSession), discard(TrainingLoadSessionWrite)

        var title: LocalizedStringKey {
            switch self {
            case .rest: "load.confirmRest"
            case .delete: "load.deleteTitle"
            case .discard: "load.discardTitle"
            }
        }

        var message: LocalizedStringKey {
            switch self {
            case .rest: "load.confirmRestMessage"
            case .delete: "load.deleteMessage"
            case .discard: "load.discardMessage"
            }
        }
    }

    @Environment(ClubAccount.self) private var account
    @Environment(\.locale) private var locale
    @State private var date = Date()
    @State private var revision = 0
    @State private var load: (Request, TrainingLoad)?
    @State private var sessions: (Request, [TrainingLoadSession])?
    @State private var loadFailure: Request?
    @State private var sessionFailure: Request?
    @State private var pendingOwner: UUID?
    @State private var pending: [TrainingLoadSessionWrite] = []
    @State private var editor = false
    @State private var confirmation: Confirm?
    @State private var confirms = false
    @State private var mutation: Task<Void, Never>?
    @State private var notice: LocalizedStringKey?
    @State private var offeredRest = false

    private var request: Request { Request(session: account.sessionID, day: talosDay(date), revision: revision) }

    var body: some View {
        let selected = request
        List {
            if account.session?.user.role == "athlete" {
                DatePicker(selection: $date, in: TrainingLoad.selectableDates(), displayedComponents: .date) {
                    trainingLoadText("load.date")
                }
                .accessibilityIdentifier("training-load-date")
                .disabled(mutation != nil)
                if let notice, pendingOwner == selected.session {
                    trainingLoadText(notice).accessibilityIdentifier("training-session-notice")
                }
                if mutation != nil { ProgressView { trainingLoadText("load.savingSession") } }
                sectionForSessions(selected)
                pendingSection(selected)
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
        .task(id: account.sessionID) { reloadPending(owner: account.sessionID) }
        .onChange(of: selected.day) { _, _ in notice = nil }
        .onChange(of: sessions?.0) { _, loaded in
            guard !offeredRest, offerRestFor == selected.day, loaded == selected,
                  TrainingLoadSessionWrite.canLog(on: selected.day) else { return }
            offeredRest = true
            if !restExists(selected), mutation == nil, !confirms { ask(.rest(selected.day)) }
        }
        .sheet(isPresented: $editor) {
            TrainingLoadSessionEditor(day: selected.day) { entry in try enqueue(entry, selected: selected) }
        }
        .alert(trainingLoadText(confirmation?.title ?? "load.confirmRest"), isPresented: $confirms,
               presenting: confirmation) { action in
            switch action {
            case .rest(let day):
                Button { saveRest(day: day, selected: selected) } label: { trainingLoadText("load.recordRest") }
            case .delete(let row):
                Button(role: .destructive) { delete(row, selected: selected) } label: { trainingLoadText("load.delete") }
            case .discard(let entry):
                Button(role: .destructive) { discard(entry, selected: selected) } label: { trainingLoadText("load.discard") }
            }
            Button(role: .cancel) {} label: { trainingLoadText("load.cancel") }
        } message: { action in trainingLoadText(action.message) }
        .onDisappear { mutation?.cancel() }
    }

    private func sectionForSessions(_ selected: Request) -> some View {
        Section {
            if let (shown, rows) = sessions, shown == selected {
                if rows.isEmpty { trainingLoadText("load.noSessions").foregroundStyle(.secondary) }
                ForEach(rows, content: savedRow)
            } else if sessionFailure == selected {
                failure("load.sessionsFailed")
            } else {
                ProgressView { trainingLoadText("load.loadingSessions") }
            }
            if TrainingLoadSessionWrite.canLog(on: selected.day) {
                Button { editor = true } label: { trainingLoadText("load.addSession") }
                    .accessibilityIdentifier("training-session-add")
                    .disabled(mutation != nil || pendingOwner != selected.session)
                if !restExists(selected) {
                    Button { ask(.rest(selected.day)) } label: { trainingLoadText("load.recordRest") }
                        .accessibilityIdentifier("training-session-rest")
                        .disabled(mutation != nil || pendingOwner != selected.session ||
                                  (sessions?.0 != selected && sessionFailure != selected))
                }
            } else {
                trainingLoadText("load.dateOutsideWindow").font(.footnote).foregroundStyle(.secondary)
            }
        } header: { trainingLoadText("load.sessions") }
    }

    private func savedRow(_ row: TrainingLoadSession) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            VStack(alignment: .leading, spacing: 4) {
                trainingLoadText(row.minutes == 0 && row.rpe == 0 ? "load.rest" : trainingSessionKind(row.kind))
                    .font(.headline)
                trainingLoadText("load.sessionValue \(row.minutes) \(row.rpe) \(row.load)")
                    .font(.subheadline.monospacedDigit())
                if row.source == "checkin" {
                    trainingLoadText("load.fromCheckIn").font(.footnote).foregroundStyle(.secondary)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("training-session-row")
            if row.source == "manual" {
                Button(role: .destructive) { ask(.delete(row)) } label: {
                    trainingLoadText("load.delete").frame(minHeight: 44)
                }
                .buttonStyle(.borderless)
                .disabled(mutation != nil)
                .accessibilityIdentifier("training-session-delete")
            } else if row.source == "checkin", row.day == talosDay() {
                NavigationLink {
                    CheckInView(day: row.day) { revision += 1 }
                } label: { Text("today.editCheckIn") }
                .disabled(mutation != nil)
            }
        }
    }

    @ViewBuilder private func pendingSection(_ selected: Request) -> some View {
        if pendingOwner == selected.session, !pending.isEmpty {
            Section {
                ForEach(pending) { entry in
                    VStack(alignment: .leading, spacing: 5) {
                        trainingLoadText(entry.isRest ? "load.rest" : trainingSessionKind(entry.kind.rawValue)).font(.headline)
                        Text(verbatim: athleteHistoryDate(entry.day, locale: locale))
                        trainingLoadText("load.sessionValue \(entry.minutes) \(entry.rpe) \(entry.minutes * entry.rpe)")
                            .font(.footnote)
                        Button { send(entry, owner: selected.session) } label: { trainingLoadText("load.retrySession") }
                            .buttonStyle(.borderless)
                        Button(role: .destructive) { ask(.discard(entry)) } label: { trainingLoadText("load.discard") }
                            .buttonStyle(.borderless)
                    }
                    .disabled(mutation != nil)
                }
            } header: {
                trainingLoadText("load.pendingSessions")
            } footer: {
                trainingLoadText("load.pendingSessionsMessage")
            }
        }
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

    private var queue: TrainingLoadSessionQueue { TrainingLoadSessionStore.queue }

    private func restExists(_ selected: Request) -> Bool {
        if pendingOwner == selected.session, pending.contains(where: { $0.day == selected.day && $0.isRest }) {
            return true
        }
        guard let (loaded, rows) = sessions, loaded == selected else { return false }
        return rows.contains { $0.minutes == 0 && $0.rpe == 0 }
    }

    private func ask(_ action: Confirm) {
        confirmation = action
        confirms = true
    }

    private func session(for owner: UUID) -> ClubSession? {
        guard account.sessionID == owner, let session = account.session, session.user.role == "athlete" else {
            return nil
        }
        return session
    }

    private func reloadPending(owner: UUID) {
        if pendingOwner != owner {
            pending = []
            notice = nil
        }
        guard let session = session(for: owner) else { return }
        pendingOwner = owner
        do { pending = try queue.entries(for: session) }
        catch { notice = "load.sessionStorageFailed" }
    }

    private func enqueue(_ entry: TrainingLoadSessionWrite, selected: Request) throws {
        guard request == selected, entry.day == selected.day, mutation == nil,
              let session = session(for: selected.session) else { throw CancellationError() }
        let queued = try queue.enqueue(entry, for: session)
        reloadPending(owner: selected.session)
        send(queued, owner: selected.session)
    }

    private func saveRest(day: String, selected: Request) {
        guard !restExists(selected) else { return }
        do {
            let entry = try TrainingLoadSessionWrite(day: day, kind: .other, minutes: 0, rpe: 0, confirmedRest: true)
            try enqueue(entry, selected: selected)
        } catch TrainingLoadSessionWrite.ValidationError.dateOutOfRange {
            notice = "load.dateOutsideWindow"
        } catch is CancellationError {
            return
        } catch {
            notice = "load.sessionStorageFailed"
        }
    }

    private func send(_ entry: TrainingLoadSessionWrite, owner: UUID) {
        guard mutation == nil, let session = session(for: owner) else { return }
        notice = nil
        mutation = Task {
            defer { mutation = nil }
            do {
                let result = try await queue.send(entry.id, for: session)
                guard owner == account.sessionID, !Task.isCancelled else { return }
                notice = result == .saved ? "load.sessionSaved" : "load.sessionErased"
                reloadPending(owner: owner)
                revision += 1
            } catch {
                guard owner == account.sessionID, !Task.isCancelled else { return }
                switch error as? ClubError {
                case .http(401): try? account.expire(owner)
                case .http(403): notice = "load.sessionConsent"
                case .http(422): notice = "load.sessionRejected"
                default: notice = "load.sessionPending"
                }
                reloadPending(owner: owner)
            }
        }
    }

    private func discard(_ entry: TrainingLoadSessionWrite, selected: Request) {
        guard mutation == nil, let session = session(for: selected.session) else { return }
        do {
            try queue.discard(entry.id, for: session)
            notice = nil
            reloadPending(owner: selected.session)
            revision += 1
        } catch { notice = "load.sessionStorageFailed" }
    }

    private func delete(_ row: TrainingLoadSession, selected: Request) {
        guard mutation == nil, request == selected, row.day == selected.day,
              let session = session(for: selected.session), row.athleteId == session.user.id,
              row.source == "manual" else { return }
        do {
            if let clientId = row.clientId.flatMap(UUID.init(uuidString:)) {
                try queue.discard(clientId, for: session)
                reloadPending(owner: selected.session)
            }
        } catch {
            notice = "load.sessionStorageFailed"
            return
        }
        notice = nil
        mutation = Task {
            defer { mutation = nil }
            do {
                try await ClubAPI(server: session.server).deleteTrainingLoadSession(row, session: session)
                TodayOfflineCache.snapshot.invalidate(for: session)
                guard selected.session == account.sessionID, !Task.isCancelled else { return }
                notice = "load.sessionDeleted"
                revision += 1
            } catch {
                guard selected.session == account.sessionID, !Task.isCancelled else { return }
                if error as? ClubError == .http(401) { try? account.expire(selected.session) }
                else { notice = "load.sessionDeleteFailed" }
            }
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
