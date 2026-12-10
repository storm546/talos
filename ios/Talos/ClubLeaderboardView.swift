import SwiftUI
import TalosCore

@MainActor
struct ClubLeaderboardView: View {
    private struct Request: Equatable {
        let owner: UUID
        let measure: ClubLeaderboard.Measure
        let period: ClubLeaderboard.Period
        let revision: Int
    }

    @Environment(ClubAccount.self) private var account
    @Environment(\.locale) private var locale
    @State private var measure = ClubLeaderboard.Measure.activeDays
    @State private var period = ClubLeaderboard.Period.all
    @State private var revision = 0
    @State private var loaded: (Request, ClubLeaderboard)?
    @State private var failed: Request?
    @State private var saving: Task<Void, Never>?
    @State private var saveFailed = false

    private var request: Request { Request(owner: account.sessionID, measure: measure, period: period, revision: revision) }

    var body: some View {
        let selected = request
        List {
            Section {
                Picker(selection: $measure) {
                    ForEach(ClubLeaderboard.Measure.allCases) { choice in measureLabel(choice).tag(choice) }
                } label: { leaderboardText("leaderboard.measure") }
                    .accessibilityIdentifier("leaderboard-measure")
                Picker(selection: $period) {
                    ForEach(ClubLeaderboard.Period.allCases) { choice in
                        leaderboardText(LocalizedStringKey("leaderboard.period." + choice.rawValue)).tag(choice)
                    }
                } label: { leaderboardText("leaderboard.period") }
                    .accessibilityIdentifier("leaderboard-period")
            } footer: {
                leaderboardText(LocalizedStringKey("leaderboard.note." + measure.rawValue))
            }
            .disabled(saving != nil)

            if let (scope, board) = loaded, scope == selected {
                rankings(board, selected: selected)
            } else if failed == selected {
                Section {
                    leaderboardText("leaderboard.loadFailed")
                    Button { revision += 1 } label: { Text("common.retry") }
                }
            } else {
                ProgressView { leaderboardText("leaderboard.loading") }
            }
        }
        .navigationTitle(leaderboardText("leaderboard.title"))
        .navigationBarTitleDisplayMode(.inline)
        .privacySensitive()
        .task(id: selected) { await load(selected) }
        .refreshable { if saving == nil { revision += 1 } }
        .onDisappear { saving?.cancel() }
    }

    @ViewBuilder private func rankings(_ board: ClubLeaderboard, selected: Request) -> some View {
        let ownRows = board.rows.filter(\.you)
        if let me = board.me {
            Section {
                if ownRows.isEmpty { leaderboardText("leaderboard.notRanked") }
                ForEach(Array(ownRows.enumerated()), id: \.offset) { _, row in
                    rowView(row, measure: board.measure, showsRate: board.measure == .jumpHeight)
                }
            } header: { leaderboardText("leaderboard.place") }
            Section {
                Button {
                    save(!me.leaderboardOptIn, selected: selected)
                } label: {
                    HStack {
                        leaderboardText("leaderboard.optIn")
                        Spacer()
                        Image(systemName: me.leaderboardOptIn ? "checkmark.circle.fill" : "circle")
                            .accessibilityHidden(true)
                    }
                    .contentShape(Rectangle())
                }
                .disabled(saving != nil)
                .accessibilityAddTraits(me.leaderboardOptIn ? .isSelected : [])
                .accessibilityIdentifier("leaderboard-opt-in")
                if me.under18 && me.leaderboardOptIn && !me.leaderboardAllowed {
                    leaderboardText("leaderboard.awaitCoach")
                }
                if saveFailed { leaderboardText("leaderboard.saveFailed") }
            } footer: { leaderboardText("leaderboard.privacy") }
        }
        if board.rows.isEmpty {
            leaderboardText("leaderboard.empty").foregroundStyle(.secondary)
        }
        let groups = Dictionary(grouping: board.rows, by: \.fpsClass)
        ForEach(groups.keys.sorted(), id: \.self) { rate in
            Section {
                ForEach(Array((groups[rate] ?? []).enumerated()), id: \.offset) { _, row in
                    rowView(row, measure: board.measure)
                }
            } header: {
                if board.measure == .jumpHeight { leaderboardText("leaderboard.fps \(rate)") }
            }
        }
    }

    private func rowView(_ row: ClubLeaderboard.Row, measure: ClubLeaderboard.Measure, showsRate: Bool = false) -> some View {
        LabeledContent {
            let value = row.value.formatted(.number.precision(.fractionLength(0...1)).locale(locale))
            switch measure {
            case .activeDays: Text(value).monospacedDigit()
            case .volume: athleteRecordText("records.kg \(value)").monospacedDigit()
            case .jumpHeight: athleteRecordText("records.cm \(value)").monospacedDigit()
            }
        } label: {
            VStack(alignment: .leading) {
                leaderboardText("leaderboard.rank \(row.rank) \(row.name)")
                if showsRate {
                    leaderboardText("leaderboard.fps \(row.fpsClass)").font(.caption).foregroundStyle(.secondary)
                } else if row.you {
                    leaderboardText("leaderboard.you").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }

    private func measureLabel(_ choice: ClubLeaderboard.Measure) -> Text {
        leaderboardText(LocalizedStringKey("leaderboard.measure." + choice.rawValue))
    }

    private func load(_ selected: Request) async {
        guard selected == request, let session = account.session else { return }
        do {
            let result = try await ClubAPI(server: session.server)
                .clubLeaderboard(selected.measure, period: selected.period, session: session)
            guard !Task.isCancelled, selected == request else { return }
            loaded = (selected, result)
        } catch {
            guard !Task.isCancelled, selected == request else { return }
            if error as? ClubError == .http(401) { try? account.expire(selected.owner) }
            else { failed = selected }
        }
    }

    private func save(_ choice: Bool, selected: Request) {
        guard saving == nil, selected == request, let session = account.session else { return }
        saveFailed = false
        saving = Task {
            defer { saving = nil }
            do {
                try await ClubAPI(server: session.server).setLeaderboardOptIn(choice, session: session)
                guard !Task.isCancelled, selected.owner == account.sessionID else { return }
                revision += 1
            } catch {
                guard !Task.isCancelled, selected.owner == account.sessionID else { return }
                if error as? ClubError == .http(401) { try? account.expire(selected.owner) }
                else { saveFailed = true }
            }
        }
    }
}

func leaderboardText(_ key: LocalizedStringKey) -> Text { Text(key, tableName: "ClubLeaderboard") }
