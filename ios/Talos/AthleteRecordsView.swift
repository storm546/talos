import SwiftUI
import TalosCore

@MainActor
struct AthleteRecordsView: View {
    @Environment(ClubAccount.self) private var account
    @Environment(\.locale) private var locale
    @State private var displayedOwner: UUID?
    @State private var records: AthleteRecords?
    @State private var exercises: [Int: TrainingExerciseName] = [:]
    @State private var failed = false
    @State private var revision = 0

    var body: some View {
        List {
            if account.session?.user.role == "athlete" {
                if displayedOwner == account.sessionID, failed {
                    athleteRecordText("records.failed")
                    Button { revision += 1 } label: { athleteRecordText("records.retry") }
                }
                if displayedOwner == account.sessionID, let records {
                    contents(records)
                } else if displayedOwner != account.sessionID || !failed {
                    ProgressView { athleteRecordText("records.loading") }
                }
                NavigationLink {
                    ClubLeaderboardView()
                } label: { leaderboardText("leaderboard.title") }
            } else {
                athleteRecordText("records.athleteRequired")
            }
        }
        .navigationTitle(athleteRecordText("records.title"))
        .navigationBarTitleDisplayMode(.inline)
        .privacySensitive()
        .refreshable { await load() }
        .task(id: Request(session: account.sessionID, revision: revision)) { await load() }
    }

    private struct Request: Equatable {
        let session: UUID
        let revision: Int
    }

    @ViewBuilder private func contents(_ data: AthleteRecords) -> some View {
        if data.records.isEmpty { athleteRecordText("records.empty") }
        ForEach(data.strength) { group in
            Section {
                ForEach(group.records) { row in
                    record(row, label: title(row))
                }
            } header: {
                Text(verbatim: exerciseName(group))
            }
        }
        let other = data.records.filter { $0.source != "set_log" }
        let field = other.filter { $0.source == "measurement" }
        let technique = other.filter { $0.source != "measurement" }
        if !field.isEmpty {
            Section {
                ForEach(field) { record($0, label: title($0)) }
            } header: { athleteRecordText("records.field") }
        }
        if !technique.isEmpty {
            Section {
                ForEach(technique) { record($0, label: title($0)) }
            } header: { athleteRecordText("records.technique") }
        }
        if !data.strength.isEmpty || data.excludedJumps > 0 {
            Section {
                if !data.strength.isEmpty { athleteRecordText("records.estimateNote") }
                if data.excludedJumps > 0 { athleteRecordText("records.excluded \(data.excludedJumps)") }
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
    }

    private func record(_ row: AthleteRecords.Record, label: Text) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            LabeledContent {
                value(row, amount: row.value, reps: row.reps).monospacedDigit()
            } label: { label }
            let date = athleteHistoryDate(row.date, locale: locale)
            if let previous = row.previous {
                athleteRecordText("records.previous \(date) \(value(row, amount: previous.value, reps: previous.reps))")
                    .font(.footnote).foregroundStyle(.secondary)
            } else {
                athleteRecordText("records.first \(date)").font(.footnote).foregroundStyle(.secondary)
            }
            if row.new { athleteRecordText("records.new").font(.footnote.weight(.semibold)) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("athlete-record-\(row.measure)")
    }

    private func title(_ row: AthleteRecords.Record) -> Text {
        let language = locale.language.languageCode?.identifier ?? "en"
        switch row.measure {
        case "heaviest_set": return athleteRecordText("records.heaviest")
        case "most_reps": return athleteRecordText("records.mostReps")
        case "estimated_1rm": return athleteRecordText("records.estimate")
        case "jump_height": return qualify("records.jump", row: row)
        case "flight_time": return qualify("records.flight", row: row)
        case "form_hold":
            if let name = (language == "bg" ? row.nameBg : row.nameEn) ?? row.exercise {
                return athleteRecordText("records.hold \(name)")
            }
            return athleteRecordText("records.holdGeneric")
        case "balance_stance":
            if row.leg == "L" { return athleteRecordText("records.balanceLeft") }
            if row.leg == "R" { return athleteRecordText("records.balanceRight") }
            return athleteRecordText("records.balance")
        case "sprint_time":
            guard let distance = row.distanceM else { return athleteRecordText("records.sprint") }
            let start: LocalizedStringKey = row.start == "crossing" ? "records.crossing" : "records.cue"
            return athleteRecordText("records.sprintDetail \(number(distance)) \(athleteRecordText(start))")
        case "agility_time":
            if row.test == "t_test" { return athleteRecordText("records.agilityT") }
            if row.test == "505" { return athleteRecordText("records.agility505") }
            return athleteRecordText("records.agility")
        default: return Text(verbatim: row.exercise ?? row.measure)
        }
    }

    private func qualify(_ title: LocalizedStringKey, row: AthleteRecords.Record) -> Text {
        guard row.view == "front" || row.view == "side" else { return athleteRecordText(title) }
        let view = athleteRecordText(row.view == "side" ? "records.side" : "records.front")
        if let rate = row.fpsClass {
            return athleteRecordText("records.cameraRate \(athleteRecordText(title)) \(view) \(rate)")
        }
        return athleteRecordText("records.camera \(athleteRecordText(title)) \(view)")
    }

    private func exerciseName(_ group: AthleteRecords.StrengthGroup) -> String {
        let language = locale.language.languageCode?.identifier ?? "en"
        return exercises[group.id]?.title(language: language) ?? group.records.first?.exercise ?? ""
    }

    private func value(_ row: AthleteRecords.Record, amount: Double, reps: Int?) -> Text {
        if row.measure == "heaviest_set", let reps { return athleteRecordText("records.set \(number(amount)) \(reps)") }
        if row.unit == "ms", row.measure != "flight_time" { return athleteRecordText("records.seconds \(number(amount / 1_000))") }
        switch row.unit {
        case "kg": return athleteRecordText("records.kg \(number(amount))")
        case "cm": return athleteRecordText("records.cm \(number(amount))")
        case "ms": return athleteRecordText("records.ms \(number(amount))")
        case "reps": return athleteRecordText("records.reps \(number(amount))")
        default: return Text(verbatim: "\(number(amount)) \(row.unit)")
        }
    }

    private func number(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...2)).locale(locale))
    }

    private func load() async {
        guard let session = account.session, session.user.role == "athlete" else { return }
        let owner = account.sessionID
        let selected = revision
        if displayedOwner != owner {
            records = nil
            exercises = [:]
        }
        displayedOwner = owner
        failed = false
        let api = ClubAPI(server: session.server)
        do {
            let reply = try await api.athleteRecords(session: session)
            guard !Task.isCancelled, account.sessionID == owner, selected == revision else { return }
            records = reply
            if !reply.strength.isEmpty, let names = try? await api.trainingExerciseNames(session: session) {
                guard !Task.isCancelled, account.sessionID == owner, selected == revision else { return }
                exercises = Dictionary(uniqueKeysWithValues: names.map { ($0.id, $0) })
            }
        } catch {
            guard !Task.isCancelled, account.sessionID == owner, selected == revision else { return }
            if error as? ClubError == .http(401) { try? account.expire(owner) }
            else { failed = true }
        }
    }
}

func athleteRecordText(_ key: LocalizedStringKey) -> Text {
    Text(key, tableName: "AthleteRecords")
}

func athleteHistoryDate(_ raw: String, locale: Locale) -> String {
    let day = String(raw.prefix(10))
    let parser = ISO8601DateFormatter()
    parser.formatOptions = [.withFullDate]
    guard let date = parser.date(from: day) else { return day }
    let formatter = DateFormatter()
    formatter.locale = locale
    formatter.timeZone = .gmt
    formatter.dateStyle = .medium
    return formatter.string(from: date)
}
