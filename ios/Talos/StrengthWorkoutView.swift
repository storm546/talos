import SwiftUI
import TalosCore

@MainActor
struct StrengthWorkoutView: View {
    var launchPlan = false

    private enum Confirmation: Identifiable {
        case duration, discardDraft(UUID), discardExercise(UUID), discardUpload(UUID)

        var id: String {
            switch self {
            case .duration: "duration"
            case .discardDraft(let id): "draft-" + id.uuidString
            case .discardExercise(let id): "exercise-" + id.uuidString
            case .discardUpload(let id): "upload-" + id.uuidString
            }
        }

        var title: LocalizedStringKey {
            switch self {
            case .duration: "strength.durationTitle"
            case .discardDraft: "strength.discardDraftTitle"
            case .discardExercise: "strength.removeExercise"
            case .discardUpload: "strength.discardUploadTitle"
            }
        }
    }

    private enum Input: Hashable {
        case title, notes, reps(UUID), load(UUID), effort(UUID), rest(UUID)
    }

    private struct FormLaunch: Identifiable {
        let id = UUID()
        let sessionID: UUID
        let target: StrengthWorkoutRepTarget
        let exercise: RecordedFormExercise
        let exerciseName: String
        let ordinal: Int
    }

    @Environment(ClubAccount.self) private var account
    @Environment(\.locale) private var locale
    @AppStorage("timer.voice") private var voiceCues = true
    @State private var timer = RunningIntervals.shared
    @State private var draft: StrengthWorkoutDraft?
    @State private var launchPlanPending = false
    @State private var completed: StrengthWorkoutSubmission?
    @State private var pending: [StrengthWorkoutSubmission] = []
    @State private var catalogue: [TrainingExerciseName]?
    @State private var displayedSessionID: UUID?
    @State private var open = false
    @State private var choosingExercise = false
    @State private var creatingExercise = false
    @State private var createdExercise = false
    @State private var catalogueFailed = false
    @State private var catalogueRevision = 0
    @State private var search = ""
    @State private var issue: LocalizedStringKey?
    @State private var upload: Task<Void, Never>?
    @State private var uploading: UUID?
    @State private var confirmation: Confirmation?
    @State private var confirms = false
    @State private var restSet: UUID?
    @State private var formLaunch: FormLaunch?
    @FocusState private var focused: Input?

    private var journal: StrengthWorkoutJournal { StrengthWorkoutStore.journal }
    private var language: String { locale.language.languageCode?.identifier ?? "en" }

    var body: some View {
        Form {
            if displayedSessionID == account.sessionID {
                if let issue {
                    strengthText(issue).foregroundStyle(.secondary)
                }
                if open {
                    if let draft {
                        editor(draft)
                    } else {
                        Button(action: begin) { strengthText("strength.start") }
                            .accessibilityIdentifier("strength-start")
                        if let session = account.session {
                            EffectiveDayPlanSection(session: session, start: begin(plan:id:), loaded: launchPrescribedWorkout)
                                .id(account.sessionID)
                            NavigationLink {
                                WorkoutTemplatesView(session: session, sessionID: account.sessionID, start: begin(template:recent:))
                            } label: {
                                workoutTemplateText("templates.title")
                            }
                            .accessibilityIdentifier("workout-templates-link")
                        }
                        if let workout = (completed ?? pending.last)?.reflectionWorkout, let session = account.session {
                            WorkoutReflectionAfterSection(workout: workout, session: session, sessionID: account.sessionID)
                                .id(workout.id)
                        }
                    }
                    if let completed { savedSummary(completed) }
                    uploads
                } else if issue == nil {
                    ProgressView()
                } else {
                    Button {
                        if let session = account.session { restore(session) }
                    } label: { strengthText("strength.retry") }
                }
            } else if account.session?.user.role == "athlete" {
                ProgressView()
            }
        }
        .privacySensitive()
        .navigationTitle(strengthText("strength.title"))
        .safeAreaInset(edge: .bottom) {
            if displayedSessionID == account.sessionID,
               let restSet, let run = timer.run, run.plan.mode == .rest, run.status == .running,
               draft?.exercises.contains(where: { $0.sets.contains(where: { $0.id == restSet }) }) == true {
                restBar(run)
            }
        }
        .toolbar {
            if focused != nil {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button { focused = nil } label: { strengthText("strength.done") }
                }
            }
        }
        .task(id: account.sessionID) {
            stopRest()
            upload?.cancel()
            draft = nil
            launchPlanPending = false
            completed = nil
            pending = []
            catalogue = nil
            open = false
            choosingExercise = false
            formLaunch = nil
            search = ""
            confirmation = nil
            confirms = false
            issue = nil
            displayedSessionID = account.sessionID
            if let session = account.session, session.user.role == "athlete" {
                restore(session)
                launchPlanPending = launchPlan && draft == nil
            }
        }
        .task(id: draft?.id) {
            if needsCatalogueRefresh { await loadCatalogue() }
        }
        .alert(strengthText(confirmation?.title ?? "strength.discardDraftTitle"), isPresented: $confirms,
               presenting: confirmation) { action in
            switch action {
            case .duration:
                Button { finish(acceptWithoutDuration: true) } label: { strengthText("strength.withoutDuration") }
            case .discardDraft(let id):
                Button(role: .destructive) { discardDraft(id) } label: { strengthText("strength.discard") }
            case .discardExercise(let id):
                Button(role: .destructive) { discardExercise(id) } label: { strengthText("strength.removeExercise") }
            case .discardUpload(let id):
                Button(role: .destructive) { discardUpload(id) } label: { strengthText("strength.discard") }
            }
            Button(role: .cancel) { confirmation = nil } label: { strengthText("strength.cancel") }
        } message: { action in
            switch action {
            case .duration: strengthText("strength.durationNote")
            case .discardDraft: strengthText("strength.discardDraftNote")
            case .discardExercise: strengthText("strength.removeExerciseNote")
            case .discardUpload: strengthText("strength.discardUploadNote")
            }
        }
        .sheet(isPresented: $choosingExercise) { exercisePicker }
        .sheet(item: $formLaunch) { launch in
            if launch.sessionID == account.sessionID {
                NavigationStack {
                    RecordedFormView(exercise: launch.exercise,
                        workoutSetLabel: workoutFormText("workoutForm.target \(launch.exerciseName) \(launch.ordinal)"),
                        applyWorkoutRepetitions: { count in try applyFormCount(count, from: launch) })
                }
            }
        }
        .onDisappear {
            upload?.cancel()
        }
    }

    @ViewBuilder private func editor(_ draft: StrengthWorkoutDraft) -> some View {
        Section {
            TextField(text: draftField(\.title)) { strengthText("strength.workoutName") }
                .accessibilityIdentifier("strength-title")
                .focused($focused, equals: .title)
            TextField(text: draftField(\.notes), axis: .vertical) { strengthText("strength.notes") }
                .lineLimit(1...4)
                .focused($focused, equals: .notes)
            LabeledContent {
                Text(draft.completedSets, format: .number.locale(locale)).monospacedDigit()
            } label: { strengthText("strength.doneSets") }
            LabeledContent {
                strengthText("strength.kg \(number(draft.volumeKg))").monospacedDigit()
            } label: { strengthText("strength.volume") }
            if draft.completedSets == 0 || draft.beforeFeeling != nil, let session = account.session {
                WorkoutReflectionBeforeButton(draft: draft, session: session, sessionID: account.sessionID) { feeling in
                    guard let current = self.draft, current.id == draft.id else { throw CancellationError() }
                    var updated = current
                    updated.beforeFeeling = feeling
                    try saveDraft(updated, replacing: current, session: session)
                }
                .id(draft.id)
            }
        }
        ForEach(draft.exercises) { exercise in
            let form = workoutForm(for: exercise.exercise)
            Section {
                ForEach(Array(exercise.sets.enumerated()), id: \.element.id) { index, set in
                    setRow(set, index: index, exercise: exercise, form: form)
                }
                Button {
                    editExercise(exercise.id) { $0.sets.append(StrengthWorkoutDraft.LiftSet()) }
                } label: { strengthText("strength.addSet") }
                    .disabled(exercise.sets.count >= 50)
                TextField(value: restBinding(exercise), format: .number.grouping(.never)) {
                    strengthText("strength.restSeconds")
                }
                .keyboardType(.numberPad)
                .focused($focused, equals: .rest(exercise.id))
                .accessibilityIdentifier("strength-rest-seconds")
                if let position = draft.exercises.firstIndex(where: { $0.id == exercise.id }) {
                    if position > 0 {
                        Button { edit { $0.moveExercise(exercise.id, by: -1) } } label: { strengthText("strength.moveUp") }
                            .accessibilityIdentifier("strength-move-up")
                    }
                    if position < draft.exercises.count - 1 {
                        Button { edit { $0.moveExercise(exercise.id, by: 1) } } label: { strengthText("strength.moveDown") }
                            .accessibilityIdentifier("strength-move-down")
                        Button { edit { $0.toggleSupersetWithNext(exercise.id) } } label: {
                            strengthText(draft.isLinkedToNext(exerciseID: exercise.id) ? "strength.unlinkNext" : "strength.linkNext")
                        }
                        .accessibilityIdentifier("strength-superset-toggle")
                    }
                }
                Button(role: .destructive) {
                    ask(.discardExercise(exercise.id))
                } label: { strengthText("strength.removeExercise") }
            } header: {
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: catalogueEntry(for: exercise.exercise).title(language: language))
                    if let group = exercise.superset { workoutTemplateText("templates.superset \(group)") }
                    if let name = guideName(for: exercise.exercise) { ExerciseGuideLink(names: [name]) }
                }
                    .accessibilityAddTraits(.isHeader)
            }
        }
        Section {
            Button {
                focused = nil
                search = ""; createdExercise = false
                choosingExercise = true
            } label: { strengthText("strength.addExercise") }
                .accessibilityIdentifier("strength-add-exercise")
            Button { finish() } label: {
                strengthText("strength.finish")
            }
            .disabled(draft.completedSets == 0)
            .accessibilityIdentifier("strength-finish")
            Button(role: .destructive) {
                ask(.discardDraft(draft.id))
            } label: { strengthText("strength.discard") }
            .accessibilityIdentifier("strength-discard-draft")
        }
    }

    @ViewBuilder private var uploads: some View {
        if !pending.isEmpty {
            Section {
                ForEach(pending) { entry in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(verbatim: entry.title).font(.headline)
                        Text(verbatim: entry.day)
                        strengthText("strength.progress \(entry.syncedSets) \(entry.sets.count)")
                            .foregroundStyle(.secondary)
                        if let duration = entry.duration {
                            Text(verbatim: Duration.seconds(duration)
                                .formatted(.units(allowed: [.hours, .minutes, .seconds], width: .abbreviated,
                                                  maximumUnitCount: 2).locale(locale)))
                                .monospacedDigit()
                        }
                        strengthText("strength.kg \(number(entry.volumeKg))")
                        if uploading == entry.id {
                            ProgressView { strengthText("strength.syncing") }
                        } else {
                            Button {
                                sync(entry.id)
                            } label: { strengthText("strength.sync") }
                                .accessibilityIdentifier("strength-sync")
                                .disabled(upload != nil)
                            Button(role: .destructive) {
                                ask(.discardUpload(entry.id))
                            } label: { strengthText("strength.discardUpload") }
                                .disabled(upload != nil)
                        }
                    }
                    .buttonStyle(.borderless)
                }
            } header: {
                strengthText("strength.pending")
            }
        }
    }

    private func savedSummary(_ entry: StrengthWorkoutSubmission) -> some View {
        Section {
            Text(verbatim: entry.title)
            LabeledContent {
                Text(entry.sets.count, format: .number.locale(locale)).monospacedDigit()
            } label: { strengthText("strength.doneSets") }
            LabeledContent {
                strengthText("strength.kg \(number(entry.volumeKg))").monospacedDigit()
            } label: { strengthText("strength.volume") }
            if let duration = entry.duration {
                LabeledContent {
                    Text(verbatim: Duration.seconds(duration)
                        .formatted(.units(allowed: [.hours, .minutes, .seconds], width: .abbreviated,
                                          maximumUnitCount: 2).locale(locale)))
                        .monospacedDigit()
                } label: { strengthText("strength.duration") }
            }
            if let prescription = entry.templatePrescription, !pending.contains(where: { $0.id == entry.id }) {
                SaveWorkoutTemplateButton(prescription: prescription)
                    .id(entry.id)
            }
        } header: {
            strengthText("strength.summary")
        }
    }

    private func setRow(_ set: StrengthWorkoutDraft.LiftSet, index: Int, exercise: StrengthWorkoutDraft.Exercise,
                        form: RecordedFormExercise?) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            strengthText("strength.set \(index + 1)").font(.headline).accessibilityAddTraits(.isHeader)
            if let reps = set.previousReps {
                if let load = set.previousLoadKg {
                    strengthText("strength.previousLoaded \(reps) \(number(load))")
                        .foregroundStyle(.secondary)
                } else {
                    strengthText("strength.previous \(reps)").foregroundStyle(.secondary)
                }
            }
            Group {
                TextField(text: setField(\.reps, set: set, exercise: exercise)) { strengthText("strength.reps") }
                    .keyboardType(.numberPad)
                    .accessibilityIdentifier("strength-set-reps")
                    .focused($focused, equals: .reps(set.id))
                TextField(text: setField(\.load, set: set, exercise: exercise)) { strengthText("strength.load") }
                    .keyboardType(.decimalPad)
                    .accessibilityIdentifier("strength-set-load")
                    .focused($focused, equals: .load(set.id))
                TextField(text: setField(\.effort, set: set, exercise: exercise)) { strengthText("strength.effort") }
                    .keyboardType(.decimalPad)
                    .focused($focused, equals: .effort(set.id))
            }
            .disabled(set.completed)

            Button {
                toggleSet(set, exercise: exercise)
            } label: {
                Label {
                    strengthText(set.completed ? "strength.undoSet" : "strength.completeSet")
                } icon: { Image(systemName: set.completed ? "checkmark.circle.fill" : "circle") }
                .frame(minHeight: 44)
            }
            .buttonStyle(.borderless)
            .accessibilityIdentifier("strength-set-completion")
            if let form, !set.completed {
                Button {
                    launchForm(form, exerciseID: exercise.id, setID: set.id)
                } label: {
                    Label { workoutFormText("workoutForm.open") } icon: { Image(systemName: "video") }
                        .frame(minHeight: 44)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(workoutFormText("workoutForm.openSet \(index + 1)"))
                .accessibilityIdentifier("workout-form-open")
            }
            if !set.completed && exercise.sets.count > 1 {
                Button(role: .destructive) {
                    editExercise(exercise.id) { $0.sets.removeAll { $0.id == set.id } }
                } label: { strengthText("strength.removeSet") }
                    .buttonStyle(.borderless)
            }
        }
        .padding(.vertical, 4)
    }

    private var exercisePicker: some View {
        NavigationStack {
            List {
                if let catalogue {
                    let filtered = catalogue.filter { item in
                        search.isEmpty || item.name.localizedCaseInsensitiveContains(search) ||
                            item.nameEn?.localizedCaseInsensitiveContains(search) == true
                    }
                    ForEach(filtered) { item in
                        Button {
                            edit { $0.exercises.append(StrengthWorkoutDraft.Exercise(exercise: item)) }
                            choosingExercise = false
                        } label: {
                            Text(verbatim: item.title(language: language))
                        }
                    }
                    if createdExercise {
                        Text("privateExercise.saved", tableName: "PrivateExercise")
                            .accessibilityIdentifier("private-exercise-saved")
                    }
                    if filtered.isEmpty { strengthText("strength.noExercises") }
                } else if catalogueFailed {
                    strengthText("strength.catalogueFailed")
                    Button { catalogueRevision += 1 } label: { strengthText("strength.retry") }
                } else {
                    ProgressView()
                }
            }
            .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always))
            .navigationTitle(strengthText("strength.addExercise"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { choosingExercise = false } label: { strengthText("strength.cancel") }
                }
                if account.session?.user.role == "athlete" {
                    ToolbarItem(placement: .primaryAction) {
                        Button { creatingExercise = true } label: {
                            Text("privateExercise.new", tableName: "PrivateExercise")
                        }
                        .accessibilityIdentifier("private-exercise-new")
                    }
                }
            }
            .task(id: catalogueRevision) { await loadCatalogue() }
            .sheet(isPresented: $creatingExercise) {
                NavigationStack {
                    PrivateExerciseEditor(save: createPrivateExercise) { creatingExercise = false }
                }
            }
        }
    }

    private func restBar(_ run: IntervalRun) -> some View {
        let remaining = run.remaining(at: timer.now).components
        let seconds = remaining.seconds + (remaining.attoseconds > 0 ? 1 : 0)
        return VStack(alignment: .leading, spacing: 5) {
            LabeledContent {
                Text(verbatim: Duration.seconds(seconds)
                    .formatted(.units(allowed: [.minutes, .seconds], width: .abbreviated,
                                      maximumUnitCount: 2).locale(locale)))
                    .font(.title2.monospacedDigit())
            } label: { strengthText("strength.rest") }
            ViewThatFits(in: .horizontal) {
                HStack { restButtons }
                VStack(alignment: .leading) { restButtons }
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 6)
        .background(.regularMaterial)
        .accessibilityIdentifier("strength-rest")
    }

    @ViewBuilder private var restButtons: some View {
        Button { timer.adjustRest(by: -15) } label: { strengthText("strength.minusRest").frame(minHeight: 44) }
        Button { timer.adjustRest(by: 15) } label: { strengthText("strength.plusRest").frame(minHeight: 44) }
        Button { stopRest() } label: { strengthText("strength.skipRest").frame(minHeight: 44) }
    }

    private func restore(_ session: ClubSession, clearIssue: Bool = false) {
        do {
            let stored = try journal.shelf(for: session)
            draft = stored.draft
            pending = stored.pending
            catalogue = stored.catalogue
            open = true
            if clearIssue { issue = nil }
        } catch {
            open = false
            issue = "strength.storageFailed"
        }
    }

    private var needsCatalogueRefresh: Bool {
        if catalogue == nil, draft?.planId != nil || draft?.templateId != nil { return true }
        return draft?.exercises.contains { exercise in
            let item = exercise.exercise
            return item.isSharedCatalogueExercise == nil && catalogueEntry(for: item).isSharedCatalogueExercise == nil &&
                item.nameEn.flatMap(RecordedFormAnalyzer.workoutExercise(named:)) != nil
        } == true
    }

    private func catalogueEntry(for exercise: TrainingExerciseName) -> TrainingExerciseName {
        catalogue?.first(where: { $0.id == exercise.id && $0.isSharedCatalogueExercise != nil }) ?? exercise
    }

    /// Built-in guide name only for an exercise the cached catalogue verifies as shared; a private name collision gets none.
    private func guideName(for exercise: TrainingExerciseName) -> String? {
        let entry = catalogueEntry(for: exercise)
        guard entry.isSharedCatalogueExercise == true, exercise.isSharedCatalogueExercise != false,
              let name = entry.nameEn, exercise.nameEn.map({ $0.lowercased() == name.lowercased() }) ?? true else { return nil }
        return name
    }

    private func workoutForm(for exercise: TrainingExerciseName) -> RecordedFormExercise? {
        let entry = catalogueEntry(for: exercise)
        guard entry.isSharedCatalogueExercise == true, let name = exercise.nameEn ?? entry.nameEn,
              entry.nameEn?.lowercased() == name.lowercased() else { return nil }
        return RecordedFormAnalyzer.workoutExercise(named: name)
    }

    private func launchForm(_ exercise: RecordedFormExercise, exerciseID: UUID, setID: UUID) {
        focused = nil
        guard displayedSessionID == account.sessionID, let session = account.session, let draft,
              let target = StrengthWorkoutRepTarget(session: session, draft: draft, exerciseID: exerciseID, setID: setID),
              let item = draft.exercises.first(where: { $0.id == exerciseID }),
              let index = item.sets.firstIndex(where: { $0.id == setID }),
              workoutForm(for: item.exercise)?.id == exercise.id else { return }
        formLaunch = FormLaunch(sessionID: account.sessionID, target: target, exercise: exercise,
                                exerciseName: item.exercise.title(language: language), ordinal: index + 1)
    }

    private func applyFormCount(_ count: Int, from launch: FormLaunch) throws {
        guard formLaunch?.id == launch.id, launch.sessionID == account.sessionID,
              displayedSessionID == account.sessionID, let session = account.session else {
            throw StrengthWorkoutJournal.JournalError.wrongAccount
        }
        do {
            draft = try journal.applyReviewedRepetitions(count, to: launch.target, for: session)
            formLaunch = nil
            issue = nil
        } catch StrengthWorkoutJournal.JournalError.draftChanged {
            restore(session)
            throw StrengthWorkoutJournal.JournalError.draftChanged
        }
    }

    private func begin() {
        guard let session = account.session else { return }
        let local = language == "bg" ? "bg" : "en"
        let bundle = Bundle.main.path(forResource: local, ofType: "lproj").flatMap(Bundle.init(path:)) ?? .main
        let title = bundle.localizedString(forKey: "strength.defaultTitle", value: nil, table: "StrengthWorkout")
        do {
            draft = try journal.begin(title: title, for: session)
            completed = nil
            issue = nil
        } catch {
            issue = "strength.storageFailed"
        }
    }

    private func begin(plan: EffectiveDayPlan, id: Int) {
        guard displayedSessionID == account.sessionID, let session = account.session else { return }
        do {
            let started = try journal.begin(plan: plan, planID: id, for: session)
            draft = started
            if plan.mode == .lighter, UserDefaults.standard.bool(forKey: AdaptiveLearning.preferenceKey(owner: session.owner)),
               let routine = plan.plans.first(where: { $0.id == id }) {
                try? WorkoutReflectionStore.journal.linkStartedWorkout(started.id, day: plan.day,
                    exerciseIDs: routine.items.map(\.exerciseId), session: session)
            }
            completed = nil
            issue = nil
        } catch ClubError.invalidResponse {
            issue = "strength.planChanged"
        } catch {
            issue = "strength.storageFailed"
        }
    }

    private func launchPrescribedWorkout(_ plan: EffectiveDayPlan, offline: Bool, hasSuggestion: Bool) {
        guard launchPlanPending else { return }
        launchPlanPending = false
        guard !hasSuggestion, plan.plans.count == 1, let planID = plan.plans.first?.id else { return }
        begin(plan: plan, id: planID)
        if offline, issue == nil { issue = "strength.offlinePlan" }
    }

    private func begin(template: WorkoutTemplate, recent: [EffectiveDayPlan.PreviousSet]) throws {
        guard displayedSessionID == account.sessionID, let session = account.session else {
            throw StrengthWorkoutJournal.JournalError.wrongAccount
        }
        draft = try journal.begin(template: template, recent: recent, for: session)
        completed = nil
        issue = nil
    }

    private func edit(_ change: (inout StrengthWorkoutDraft) -> Void) {
        guard let session = account.session, let previous = draft else { return }
        var next = previous
        change(&next)
        do {
            try saveDraft(next, replacing: previous, session: session)
        } catch StrengthWorkoutJournal.JournalError.draftChanged {
            restore(session)
            issue = "strength.draftChanged"
        } catch {
            issue = "strength.storageFailed"
        }
    }

    private func saveDraft(_ next: StrengthWorkoutDraft, replacing previous: StrengthWorkoutDraft,
                           session: ClubSession) throws {
        try journal.update(next, replacing: previous, for: session)
        draft = next
        issue = nil
    }

    private func editExercise(_ id: UUID, _ change: (inout StrengthWorkoutDraft.Exercise) -> Void) {
        edit { draft in
            if let index = draft.exercises.firstIndex(where: { $0.id == id }) {
                change(&draft.exercises[index])
            }
        }
    }

    private func draftField(_ path: WritableKeyPath<StrengthWorkoutDraft, String>) -> Binding<String> {
        Binding(get: { draft?[keyPath: path] ?? "" }, set: { value in edit { $0[keyPath: path] = value } })
    }

    private func setField(_ path: WritableKeyPath<StrengthWorkoutDraft.LiftSet, String>,
                          set: StrengthWorkoutDraft.LiftSet, exercise: StrengthWorkoutDraft.Exercise) -> Binding<String> {
        Binding(get: {
            draft?.exercises.first(where: { $0.id == exercise.id })?.sets
                .first(where: { $0.id == set.id })?[keyPath: path] ?? ""
        }, set: { value in
            editExercise(exercise.id) {
                if let index = $0.sets.firstIndex(where: { $0.id == set.id && !$0.completed }) {
                    $0.sets[index][keyPath: path] = value
                }
            }
        })
    }

    private func restBinding(_ exercise: StrengthWorkoutDraft.Exercise) -> Binding<Int> {
        Binding(get: {
            draft?.exercises.first(where: { $0.id == exercise.id })?.restSeconds ?? exercise.restSeconds
        }, set: { seconds in
            editExercise(exercise.id) { $0.restSeconds = min(max(seconds, 0), 900) }
        })
    }

    private func toggleSet(_ set: StrengthWorkoutDraft.LiftSet, exercise: StrengthWorkoutDraft.Exercise) {
        focused = nil
        if !set.completed && !set.canComplete {
            issue = "strength.invalidSet"
            return
        }
        editExercise(exercise.id) {
            if let index = $0.sets.firstIndex(where: { $0.id == set.id }) {
                $0.sets[index].completed = !set.completed
            }
        }
        guard issue == nil else { return }
        if set.completed {
            if restSet == set.id { stopRest() }
        } else if exercise.restSeconds > 0, draft?.restsAfter(exerciseID: exercise.id, setID: set.id) == true {
            if let run = timer.run, run.status != .finished, run.plan.mode != .rest { return }
            restSet = set.id
            timer.start(IntervalPlan(mode: .rest, rest: exercise.restSeconds), voice: voiceCues, locale: locale)
        }
    }

    private func stopRest() {
        if restSet != nil, timer.run?.plan.mode == .rest { timer.stop() }
        restSet = nil
    }

    private func finish(acceptWithoutDuration: Bool = false) {
        guard let session = account.session, let draft else { return }
        focused = nil
        do {
            let entry = try journal.finish(draft.id, for: session, acceptWithoutDuration: acceptWithoutDuration)
            stopRest()
            restore(session, clearIssue: true)
            completed = entry
            if upload == nil { sync(entry.id) }
        } catch StrengthWorkoutSubmission.PrepareError.durationTooLong {
            ask(.duration)
        } catch let error as StrengthWorkoutSubmission.PrepareError {
            switch error {
            case .invalidTitle: issue = "strength.invalidTitle"
            case .invalidNotes: issue = "strength.invalidNotes"
            case .dayExpired: issue = "strength.expired"
            case .noCompletedSets, .invalidSet: issue = "strength.invalidSet"
            case .durationTooLong: break
            }
        } catch {
            issue = "strength.storageFailed"
        }
    }

    private func discardDraft(_ id: UUID) {
        guard let session = account.session else { return }
        do {
            try journal.discardDraft(id, for: session)
            stopRest()
            restore(session, clearIssue: true)
        } catch {
            issue = "strength.storageFailed"
        }
    }

    private func discardExercise(_ id: UUID) {
        if let exercise = draft?.exercises.first(where: { $0.id == id }),
           exercise.sets.contains(where: { $0.id == restSet }) { stopRest() }
        edit { $0.removeExercise(id) }
    }

    private func discardUpload(_ id: UUID) {
        guard let session = account.session else { return }
        do {
            try journal.discardSubmission(id, for: session)
            if completed?.id == id { completed = nil }
            restore(session, clearIssue: true)
        } catch {
            issue = "strength.storageFailed"
        }
    }

    private func sync(_ id: UUID) {
        guard let session = account.session, upload == nil else { return }
        let sessionID = account.sessionID
        let attempted = pending.first { $0.id == id }
        issue = nil
        uploading = id
        upload = Task {
            defer { uploading = nil; upload = nil }
            do {
                let sent = try await journal.sync(id, for: session)
                guard !Task.isCancelled, account.sessionID == sessionID else { return }
                restore(session)
                if sent == .saved, completed == nil, draft == nil { completed = attempted }
                if sent == .erased, completed?.id == id { completed = nil }
                issue = sent == .saved ? "strength.saved" : "strength.erased"
            } catch {
                guard !Task.isCancelled, account.sessionID == sessionID else { return }
                restore(session)
                switch error as? ClubError {
                case .http(401): try? account.expire(sessionID)
                case .http(403): issue = "strength.forbidden"
                case .http(422): issue = "strength.rejected"
                default: issue = "strength.pendingMessage"
                }
            }
        }
    }

    private func loadCatalogue() async {
        guard let session = account.session else { return }
        let id = account.sessionID
        catalogueFailed = false
        do {
            let fetched = try await ClubAPI(server: session.server).trainingExerciseNames(session: session)
            guard !Task.isCancelled, account.sessionID == id else { return }
            try journal.setCatalogue(fetched, for: session)
            catalogue = fetched
        } catch {
            guard !Task.isCancelled, account.sessionID == id else { return }
            if error as? ClubError == .http(401) { try? account.expire(id) }
            catalogueFailed = true
        }
    }

    /// Saves the exercise for the signed-in athlete, then refreshes and persists the catalogue so the picker lists it.
    private func createPrivateExercise(_ exercise: PrivateExercise) async throws {
        guard let session = account.session, session.user.role == "athlete" else { throw ClubError.http(401) }
        let id = account.sessionID
        let api = ClubAPI(server: session.server)
        let created = try await api.createPrivateExercise(exercise, session: session)
        guard account.sessionID == id else { return }
        var items = (try? await api.trainingExerciseNames(session: session)) ?? catalogue ?? []
        if !items.contains(where: { $0.id == created.id }) { items.append(created) }
        guard account.sessionID == id else { return }
        try? journal.setCatalogue(items, for: session)
        catalogue = items
        search = created.name
        createdExercise = true
    }

    private func ask(_ action: Confirmation) {
        confirmation = action
        confirms = true
    }

    private func number(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...2)).locale(locale))
    }

    private func strengthText(_ key: LocalizedStringKey) -> Text {
        Text(key, tableName: "StrengthWorkout")
    }
}
