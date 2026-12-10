import HealthKit
import SwiftUI
import TalosCore

@MainActor
struct HealthWorkoutImportView: View {
    private struct Selected: Identifiable {
        let workout: HealthWorkout
        let sessionID: UUID

        var id: UUID { workout.id }
    }

    private struct DiscardSelection {
        let pending: HealthWorkoutImport.Pending
        let sessionID: UUID
    }

    private struct Request: Equatable {
        let sessionID: UUID
        let revision: Int
    }

    let workouts: [HealthWorkout]

    @Environment(ClubAccount.self) private var account
    @Environment(\.locale) private var locale
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dismiss) private var dismiss
    @State private var revision = 0
    @State private var loadedSessionID: UUID?
    @State private var review: HealthWorkoutImport.Review?
    @State private var pending: [HealthWorkoutImport.Pending] = []
    @State private var selected: Selected?
    @State private var initiallySelectedID: UUID?
    @State private var discardSelection: DiscardSelection?
    @State private var confirmsDiscard = false
    @State private var notice: LocalizedStringKey?
    @State private var readFailed = false
    @State private var submission: Task<Void, Never>?

    init(workouts: [HealthWorkout], initiallySelectedID: UUID? = nil) {
        self.workouts = workouts
        _initiallySelectedID = State(initialValue: initiallySelectedID)
    }

    private var request: Request { Request(sessionID: account.sessionID, revision: revision) }
    private var store: HealthWorkoutImportStore { .shared }

    var body: some View {
        let current = request
        List {
            if account.session?.user.role != "athlete" {
                workoutImportText("workoutImport.athleteRequired").foregroundStyle(.secondary)
            } else if loadedSessionID == current.sessionID {
                if let notice { workoutImportText(notice) }
                if submission != nil {
                    ProgressView { workoutImportText("workoutImport.saving") }
                }
                if !pending.isEmpty {
                    Section {
                        ForEach(pending, content: pendingRow)
                    } header: {
                        workoutImportText("workoutImport.pending")
                    } footer: {
                        workoutImportText("workoutImport.pendingNote")
                    }
                    .privacySensitive()
                }
                if let review {
                    offersSection(review, sessionID: current.sessionID)
                }
                if readFailed {
                    Section {
                        workoutImportText("workoutImport.readFailed").foregroundStyle(.secondary)
                        Button { revision += 1 } label: { workoutImportText("workoutImport.refresh") }
                    }
                } else if review == nil {
                    ProgressView { workoutImportText("workoutImport.loading") }
                }
            } else {
                ProgressView { workoutImportText("workoutImport.loading") }
            }
        }
        .navigationTitle(workoutImportText("workoutImport.title"))
        .toolbar {
            if account.session?.user.role == "athlete" {
                ToolbarItem(placement: .primaryAction) {
                    Button { revision += 1 } label: { Image(systemName: "arrow.clockwise") }
                        .accessibilityLabel(workoutImportText("workoutImport.refresh"))
                        .disabled(submission != nil)
                }
            }
        }
        .task(id: current) { await load(current) }
        .sheet(item: $selected) { selection in
            if account.sessionID == selection.sessionID {
                NavigationStack {
                    HealthWorkoutConfirmation(workout: selection.workout) { kind, minutes, rpe in
                        confirm(selection, kind: kind, minutes: minutes, rpe: rpe)
                    }
                }
            }
        }
        .alert(workoutImportText("workoutImport.discardTitle"), isPresented: $confirmsDiscard,
               presenting: discardSelection) { selection in
            Button(role: .destructive) {
                discard(selection)
            } label: {
                workoutImportText("workoutImport.discard")
            }
            Button(role: .cancel) {} label: { workoutImportText("workoutImport.cancel") }
        } message: { _ in
            workoutImportText("workoutImport.discardNote")
        }
        .onChange(of: account.sessionID) { _, _ in
            selected = nil
            initiallySelectedID = nil
            discardSelection = nil
            confirmsDiscard = false
            submission?.cancel()
            review = nil
            pending = []
            notice = nil
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background, !workouts.isEmpty { dismiss() }
        }
        .onDisappear {
            submission?.cancel()
        }
    }

    private func offersSection(_ review: HealthWorkoutImport.Review, sessionID: UUID) -> some View {
        Section {
            if review.offers.isEmpty {
                workoutImportText("workoutImport.empty").foregroundStyle(.secondary)
            }
            ForEach(review.offers) { workout in
                VStack(alignment: .leading, spacing: 8) {
                    HealthWorkoutImportSummary(workout: workout)
                    Button {
                        selected = Selected(workout: workout, sessionID: sessionID)
                    } label: {
                        workoutImportText("workoutImport.review")
                    }
                    .accessibilityHint(workoutImportText("workoutImport.reviewHint"))
                    .accessibilityIdentifier("apple-health-workout-review")
                    Button {
                        decline(workout, sessionID: sessionID)
                    } label: {
                        workoutImportText("workoutImport.dismiss")
                    }
                    .foregroundStyle(.secondary)
                }
                .buttonStyle(.borderless)
                .disabled(submission != nil)
            }
        } header: {
            workoutImportText("workoutImport.available")
        } footer: {
            if !workouts.isEmpty {
                if review.checkedServer {
                    workoutImportText("workoutImport.checked")
                } else if !review.offers.isEmpty {
                    workoutImportText("workoutImport.unchecked")
                }
            }
        }
        .privacySensitive()
    }

    private func pendingRow(_ entry: HealthWorkoutImport.Pending) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 4) {
                workoutImportText(workoutImportKind(entry.kind)).font(.headline)
                Text(verbatim: workoutDayLabel(entry.day, locale: locale)).foregroundStyle(.secondary)
                workoutImportText("workoutImport.summary \(entry.minutes) \(entry.rpe)")
                    .font(.subheadline)
            }
            .accessibilityElement(children: .combine)
            Button {
                send(entry)
            } label: {
                workoutImportText("workoutImport.retry")
            }
            .accessibilityIdentifier("apple-health-workout-retry")
            Button {
                discardSelection = DiscardSelection(pending: entry, sessionID: account.sessionID)
                confirmsDiscard = true
            } label: {
                workoutImportText("workoutImport.discard")
            }
            .foregroundStyle(.secondary)
        }
        .buttonStyle(.borderless)
        .disabled(submission != nil)
    }

    private func load(_ selected: Request) async {
        guard request == selected, let session = account.session, session.user.role == "athlete" else { return }
        if loadedSessionID != selected.sessionID {
            review = nil
            pending = []
            loadedSessionID = selected.sessionID
        }
        readFailed = false
        do {
            pending = try store.pending(for: session)
            let result = try await store.review(workouts, for: session)
            guard !Task.isCancelled, request == selected else { return }
            review = result
            if let initiallySelectedID {
                self.initiallySelectedID = nil
                if let workout = result.offers.first(where: { $0.id == initiallySelectedID }) {
                    self.selected = Selected(workout: workout, sessionID: selected.sessionID)
                }
            }
        } catch {
            guard !Task.isCancelled, request == selected else { return }
            if error as? ClubError == .http(401) { try? account.expire(selected.sessionID) }
            readFailed = true
        }
    }

    private func decline(_ workout: HealthWorkout, sessionID: UUID) {
        guard sessionID == account.sessionID, let session = account.session, submission == nil else { return }
        do {
            try store.dismiss(workout, for: session)
            review = nil
            notice = "workoutImport.dismissed"
            revision += 1
        } catch {
            notice = "workoutImport.dismissFailed"
        }
    }

    private func confirm(_ selection: Selected, kind: HealthWorkoutImport.Kind, minutes: Int, rpe: Int) -> Bool {
        guard selection.sessionID == account.sessionID, submission == nil, let session = account.session else { return false }
        do {
            let item = try store.enqueue(selection.workout, kind: kind, minutes: minutes, rpe: rpe, for: session)
            if !pending.contains(where: { $0.id == item.id }) { pending.append(item) }
            review = nil
            revision += 1
            send(item)
            return true
        } catch {
            return false
        }
    }

    private func discard(_ selection: DiscardSelection) {
        guard selection.sessionID == account.sessionID, submission == nil, let session = account.session else { return }
        do {
            try store.discard(selection.pending, for: session)
            pending.removeAll { $0.id == selection.pending.id }
            notice = "workoutImport.discarded"
            revision += 1
        } catch {
            notice = "workoutImport.discardFailed"
        }
    }

    private func send(_ entry: HealthWorkoutImport.Pending) {
        guard submission == nil, let session = account.session, session.user.role == "athlete" else { return }
        let sessionID = account.sessionID
        notice = nil
        submission = Task {
            defer { submission = nil }
            guard !Task.isCancelled, sessionID == account.sessionID else { return }
            do {
                let outcome = try await store.send(entry, for: session)
                guard !Task.isCancelled, sessionID == account.sessionID else { return }
                switch outcome {
                case .saved: notice = "workoutImport.saved"
                case .erased: notice = "workoutImport.erased"
                }
                revision += 1
            } catch {
                guard !Task.isCancelled, sessionID == account.sessionID else { return }
                switch error as? ClubError {
                case .http(401):
                    try? account.expire(sessionID)
                case .http(403):
                    notice = "workoutImport.saveForbidden"
                case .http(422):
                    notice = "workoutImport.saveInvalid"
                default:
                    notice = "workoutImport.saveUnconfirmed"
                }
            }
        }
    }
}

@MainActor
private struct HealthWorkoutConfirmation: View {
    let workout: HealthWorkout
    let onConfirm: (HealthWorkoutImport.Kind, Int, Int) -> Bool

    @Environment(\.dismiss) private var dismiss
    @FocusState private var editingMinutes: Bool
    @State private var kind: HealthWorkoutImport.Kind?
    @State private var minutes: Int?
    @State private var rpe: Int?
    @State private var failed = false

    init(workout: HealthWorkout, onConfirm: @escaping (HealthWorkoutImport.Kind, Int, Int) -> Bool) {
        self.workout = workout
        self.onConfirm = onConfirm
        _minutes = State(initialValue: HealthWorkoutImport.activeMinutes(workout))
    }

    var body: some View {
        Form {
            Section {
                HealthWorkoutImportSummary(workout: workout)
            }
            Section {
                Picker(selection: $kind) {
                    workoutImportText("workoutImport.selectCategory").tag(Optional<HealthWorkoutImport.Kind>.none)
                    ForEach(HealthWorkoutImport.Kind.allCases) {
                        workoutImportText(workoutImportKind($0)).tag(Optional($0))
                    }
                } label: {
                    workoutImportText("workoutImport.category")
                }
                TextField(value: $minutes, format: .number.grouping(.never)) {
                    workoutImportText("workoutImport.minutes")
                }
                .keyboardType(.numberPad)
                .focused($editingMinutes)
                Picker(selection: $rpe) {
                    workoutImportText("workoutImport.selectRPE").tag(Optional<Int>.none)
                    ForEach(0...10, id: \.self) { Text($0, format: .number).tag(Optional($0)) }
                } label: {
                    workoutImportText("workoutImport.rpe")
                }
            } footer: {
                workoutImportText("workoutImport.requirements")
            }
            Section {
                Button(action: save) { workoutImportText("workoutImport.confirm") }
                    .disabled(kind == nil || rpe == nil || !(1...600).contains(minutes ?? 0))
                    .accessibilityIdentifier("apple-health-workout-confirm")
                if failed { workoutImportText("workoutImport.prepareFailed").foregroundStyle(.secondary) }
            } footer: {
                workoutImportText("workoutImport.confirmNote")
            }
        }
        .privacySensitive()
        .navigationTitle(workoutImportText("workoutImport.reviewTitle"))
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button { dismiss() } label: { workoutImportText("workoutImport.cancel") }
            }
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button { editingMinutes = false } label: { workoutImportText("workoutImport.done") }
            }
        }
    }

    private func save() {
        guard let kind, let minutes, let rpe, (1...600).contains(minutes), (0...10).contains(rpe) else { return }
        failed = !onConfirm(kind, minutes, rpe)
        if !failed { dismiss() }
    }
}

struct HealthWorkoutImportSummary: View {
    let workout: HealthWorkout

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            workoutImportText(workoutImportActivity(workout.activity)).font(.headline)
            if let minutes = HealthWorkoutImport.activeMinutes(workout) {
                workoutImportText("workoutImport.recordedMinutes \(minutes)")
                    .monospacedDigit()
            }
            Text(workout.start, format: .dateTime.day().month(.abbreviated).hour().minute())
            Text(verbatim: workout.source.name)
        }
        .accessibilityElement(children: .combine)
    }
}

func workoutImportText(_ key: LocalizedStringKey) -> Text {
    Text(key, tableName: "WorkoutImport")
}

private func workoutImportKind(_ kind: HealthWorkoutImport.Kind) -> LocalizedStringKey {
    switch kind {
    case .practice: "workoutImport.kind.practice"
    case .gym: "workoutImport.kind.gym"
    case .match: "workoutImport.kind.match"
    case .conditioning: "workoutImport.kind.conditioning"
    case .other: "workoutImport.kind.other"
    }
}

private func workoutImportActivity(_ raw: UInt) -> LocalizedStringKey {
    switch HKWorkoutActivityType(rawValue: raw) {
    case .running: "workoutImport.activity.run"
    case .walking, .hiking: "workoutImport.activity.walk"
    case .cycling: "workoutImport.activity.cycle"
    case .traditionalStrengthTraining, .functionalStrengthTraining: "workoutImport.activity.strength"
    case .swimming: "workoutImport.activity.swim"
    case .yoga: "workoutImport.activity.yoga"
    default: "workoutImport.activity.other"
    }
}

private func workoutDayLabel(_ day: String, locale: Locale) -> String {
    let iso = Date.ISO8601FormatStyle(timeZone: .gmt).year().month().day().dateSeparator(.dash)
    let localized = Date.FormatStyle(date: .abbreviated, time: .omitted, locale: locale,
                                     calendar: Calendar(identifier: .gregorian), timeZone: .gmt)
    return (try? iso.parse(day))?.formatted(localized) ?? day
}
