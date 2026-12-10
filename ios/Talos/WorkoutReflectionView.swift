import SwiftUI
import TalosCore

@MainActor
struct WorkoutReflectionBeforeButton: View {
    let draft: StrengthWorkoutDraft
    let session: ClubSession
    let sessionID: UUID
    let save: (WorkoutReflection.Before?) throws -> Void

    @Environment(ClubAccount.self) private var account
    @State private var open = false

    var body: some View {
        Button {
            open = true
        } label: {
            if let feeling = draft.beforeFeeling {
                workoutReflectionText("reflection.beforeValue \(beforeText(feeling))")
            } else {
                workoutReflectionText("reflection.beforePrompt")
            }
        }
        .accessibilityIdentifier("workout-reflection-before")
        .sheet(isPresented: $open) {
            let entries = (try? WorkoutReflectionStore.journal.entries(for: session)) ?? []
            let previous = draft.reflectionWorkout(completedOnly: false).flatMap {
                WorkoutReflection.previous(for: $0, in: entries)
            }
            WorkoutReflectionPicker(title: "reflection.beforePrompt", choices: WorkoutReflection.Before.allCases,
                                    selected: draft.beforeFeeling, label: beforeText, previous: previous) { choice in
                try requireReflectionSession(account, sessionID)
                try save(choice)
            }
        }
    }
}

@MainActor
struct WorkoutReflectionAfterSection: View {
    let workout: WorkoutReflection.Workout
    let session: ClubSession
    let sessionID: UUID

    @Environment(ClubAccount.self) private var account
    @State private var history: [WorkoutReflection] = []
    @State private var open = false
    @State private var loadFailed = false

    private var journal: WorkoutReflectionJournal { WorkoutReflectionStore.journal }
    private var entry: WorkoutReflection? { history.first { $0.id == workout.id } }

    var body: some View {
        Section {
            if loadFailed {
                workoutReflectionText("reflection.storageFailed").foregroundStyle(.secondary)
                Button { load() } label: { workoutReflectionText("reflection.retry") }
            } else {
                Button {
                    open = true
                } label: {
                    if let feeling = entry?.after {
                        workoutReflectionText("reflection.afterValue \(afterText(feeling))")
                    } else {
                        workoutReflectionText("reflection.afterPrompt")
                    }
                }
                .accessibilityIdentifier("workout-reflection-after")
            }
        }
        .task(id: journal.revision(for: session)) { load() }
        .sheet(isPresented: $open) {
            let previous = WorkoutReflection.previous(for: workout, in: history)
            WorkoutReflectionPicker(title: "reflection.afterPrompt", choices: WorkoutReflection.After.allCases,
                                    selected: entry?.after, label: afterText, previous: previous) { choice in
                try requireReflectionSession(account, sessionID)
                if let choice, entry != nil { try journal.edit(workout.id, feeling: choice, session: session) }
                else if let choice { try journal.save(choice, for: workout, session: session) }
                else { try journal.remove(workout.id, session: session) }
            }
        }
    }

    private func load() {
        do {
            try requireReflectionSession(account, sessionID)
            history = try journal.entries(for: session)
            loadFailed = false
        } catch {
            history = []
            loadFailed = true
        }
    }
}

@MainActor
struct WorkoutReflectionHistoryView: View {
    @Environment(ClubAccount.self) private var account
    @State private var edited: WorkoutReflection?

    var body: some View {
        List {
            if let session = account.session, session.user.role == "athlete" {
                WorkoutReflectionHistorySection(range: nil, session: session, sessionID: account.sessionID, edited: $edited)
                    .id(account.sessionID)
            } else {
                workoutReflectionText("reflection.athleteRequired")
            }
        }
        .workoutReflectionEditor($edited, sessionID: account.sessionID)
        .navigationTitle(workoutReflectionText("reflection.history"))
        .navigationBarTitleDisplayMode(.inline)
        .privacySensitive()
    }
}

extension View {
    /// Presents the after-training editor from a list-level ancestor so the sheet
    /// survives lazy row creation and recycling inside the history list.
    @MainActor
    func workoutReflectionEditor(_ edited: Binding<WorkoutReflection?>, sessionID: UUID) -> some View {
        sheet(item: edited) { entry in
            WorkoutReflectionEditSheet(entry: entry, sessionID: sessionID)
        }
    }
}

@MainActor
private struct WorkoutReflectionEditSheet: View {
    let entry: WorkoutReflection
    let sessionID: UUID

    @Environment(ClubAccount.self) private var account

    var body: some View {
        if account.sessionID == sessionID, let session = account.session, session.user.role == "athlete" {
            WorkoutReflectionPicker(title: "reflection.afterPrompt", choices: WorkoutReflection.After.allCases,
                                    selected: entry.after, label: afterText, previous: nil) { choice in
                try requireReflectionSession(account, sessionID)
                let journal = WorkoutReflectionStore.journal
                if let choice { try journal.edit(entry.id, feeling: choice, session: session) }
                else { try journal.remove(entry.id, session: session) }
            }
        }
    }
}

@MainActor
struct WorkoutReflectionHistorySection: View {
    let range: WeekRange?
    let session: ClubSession
    let sessionID: UUID
    @Binding var edited: WorkoutReflection?

    @Environment(ClubAccount.self) private var account
    @Environment(\.locale) private var locale
    @State private var entries: [WorkoutReflection]?
    @State private var loadFailed = false
    @State private var clearFailed = false
    @State private var confirmClear = false

    private var journal: WorkoutReflectionJournal { WorkoutReflectionStore.journal }
    private var visibleEntries: [WorkoutReflection] {
        guard let range else { return entries ?? [] }
        return (entries ?? []).filter { (range.firstDay...range.lastDay).contains($0.workout.day) }
    }

    var body: some View {
        Section {
            if account.sessionID == sessionID {
                if loadFailed || clearFailed {
                    workoutReflectionText("reflection.storageFailed").foregroundStyle(.secondary)
                    Button { load() } label: { workoutReflectionText("reflection.retry") }
                }
                if entries != nil {
                    if visibleEntries.isEmpty {
                        workoutReflectionText(range == nil ? "reflection.empty" : "reflection.weekEmpty")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(visibleEntries) { entry in row(entry) }
                    }
                }
                if range != nil {
                    NavigationLink { WorkoutReflectionHistoryView() } label: { workoutReflectionText("reflection.history") }
                        .accessibilityIdentifier("week-reflection-history")
                } else if !visibleEntries.isEmpty {
                    Button(role: .destructive) { confirmClear = true } label: { workoutReflectionText("reflection.clear") }
                        .accessibilityIdentifier("workout-reflection-clear")
                }
            }
        } header: {
            if range != nil { workoutReflectionText("reflection.week") }
        } footer: {
            if !visibleEntries.isEmpty || range == nil { workoutReflectionText("reflection.private") }
        }
        .privacySensitive()
        .task(id: journal.revision(for: session)) { load() }
        .alert(workoutReflectionText("reflection.clear"), isPresented: $confirmClear) {
            Button(role: .destructive) { clear() } label: { workoutReflectionText("reflection.delete") }
            Button(role: .cancel) {} label: { workoutReflectionText("reflection.cancel") }
        } message: { workoutReflectionText("reflection.clearConfirm") }
    }

    private func row(_ entry: WorkoutReflection) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(verbatim: entry.workout.title).font(.headline)
            Text(verbatim: reflectionDate(entry.workout.day, locale: locale)).foregroundStyle(.secondary)
            if let before = entry.workout.before {
                workoutReflectionText("reflection.beforeValue \(beforeText(before))").foregroundStyle(.secondary)
            }
            Button { edited = entry } label: { workoutReflectionText("reflection.afterValue \(afterText(entry.after))") }
                .buttonStyle(.borderless)
                .accessibilityIdentifier("workout-reflection-edit")
        }
    }

    private func clear() {
        do {
            try requireReflectionSession(account, sessionID)
            try journal.clear(session: session)
        } catch { clearFailed = true }
    }

    private func load() {
        do {
            try requireReflectionSession(account, sessionID)
            entries = try journal.entries(for: session)
            loadFailed = false
            clearFailed = false
        } catch {
            entries = nil
            loadFailed = true
        }
    }
}

@MainActor
private struct WorkoutReflectionPicker<Choice: Hashable>: View {
    let title: LocalizedStringKey
    let choices: [Choice]
    let selected: Choice?
    let label: (Choice) -> Text
    let previous: WorkoutReflection?
    let save: (Choice?) throws -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @State private var confirmRemove = false
    @State private var failed = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if let previous {
                        let day = reflectionDate(previous.workout.day, locale: locale)
                        workoutReflectionText("reflection.previous \(day) \(afterText(previous.after))")
                    }
                    if failed { workoutReflectionText("reflection.storageFailed").foregroundStyle(.secondary) }
                    ForEach(choices, id: \.self) { choice in
                        Button { update(choice) } label: {
                            HStack {
                                label(choice)
                                Spacer()
                                if choice == selected { Image(systemName: "checkmark") }
                            }
                        }
                        .accessibilityAddTraits(choice == selected ? [.isSelected] : [])
                    }
                } footer: { workoutReflectionText("reflection.private") }
            }
            .privacySensitive()
            .navigationTitle(workoutReflectionText(title))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { workoutReflectionText("reflection.cancel") }
                        .accessibilityIdentifier("workout-reflection-cancel")
                }
                if selected != nil {
                    ToolbarItem(placement: .bottomBar) {
                        Button(role: .destructive) { confirmRemove = true } label: { workoutReflectionText("reflection.remove") }
                            .accessibilityIdentifier("workout-reflection-remove")
                    }
                }
            }
            .alert(workoutReflectionText("reflection.remove"), isPresented: $confirmRemove) {
                Button(role: .destructive) { update(nil) } label: { workoutReflectionText("reflection.delete") }
                Button(role: .cancel) {} label: { workoutReflectionText("reflection.cancel") }
            } message: { workoutReflectionText("reflection.removeConfirm") }
        }
    }

    private func update(_ choice: Choice?) {
        do {
            try save(choice)
            dismiss()
        } catch { failed = true }
    }
}

@MainActor
private func requireReflectionSession(_ account: ClubAccount, _ sessionID: UUID) throws {
    guard account.sessionID == sessionID, account.session?.user.role == "athlete" else { throw CancellationError() }
}

private func beforeText(_ feeling: WorkoutReflection.Before) -> Text {
    switch feeling {
    case .lowEnergy: workoutReflectionText("reflection.lowEnergy")
    case .steady: workoutReflectionText("reflection.steady")
    case .energized: workoutReflectionText("reflection.energized")
    }
}

private func afterText(_ feeling: WorkoutReflection.After) -> Text {
    switch feeling {
    case .easy: workoutReflectionText("reflection.easy")
    case .manageable: workoutReflectionText("reflection.manageable")
    case .tooHard: workoutReflectionText("reflection.tooHard")
    }
}

private func reflectionDate(_ day: String, locale: Locale) -> String {
    let parser = ISO8601DateFormatter()
    parser.formatOptions = [.withFullDate]
    guard let date = parser.date(from: day) else { return day }
    let formatter = DateFormatter()
    formatter.locale = locale
    formatter.timeZone = .gmt
    formatter.dateStyle = .medium
    return formatter.string(from: date)
}

func workoutReflectionText(_ key: LocalizedStringKey) -> Text {
    Text(key, tableName: "WorkoutReflection")
}
