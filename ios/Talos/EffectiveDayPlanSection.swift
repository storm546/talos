import SwiftUI
import TalosCore
import UIKit

struct EffectiveDayPlanSection: View {
    let session: ClubSession
    let start: (EffectiveDayPlan, Int) -> Void
    let loaded: (EffectiveDayPlan, Bool, Bool) -> Void

    private struct LoadedPlan {
        let plan: EffectiveDayPlan
        let request: String
        let offline: Bool
    }

    @Environment(ClubAccount.self) private var account
    @Environment(\.locale) private var locale
    @Environment(\.scenePhase) private var scenePhase
    @State private var date = Date()
    @State private var snapshot: LoadedPlan?
    @State private var loadFailed = false
    @State private var changeFailed = false
    @State private var saving = false
    @State private var revision = 0
    @State private var lighterSuggestion: AdaptiveWorkout.Suggestion?
    @State private var lastOutcome: (day: String, after: WorkoutReflection.After)?
    @AppStorage private var enabled: Bool

    init(session: ClubSession, start: @escaping (EffectiveDayPlan, Int) -> Void,
         loaded: @escaping (EffectiveDayPlan, Bool, Bool) -> Void) {
        self.session = session
        self.start = start
        self.loaded = loaded
        _enabled = AppStorage(wrappedValue: false, AdaptiveLearning.preferenceKey(owner: session.owner))
    }

    private var day: String { talosDay(date) }
    private var language: String { locale.language.languageCode?.identifier == "bg" ? "bg" : "en" }
    private var cache: TodaySnapshotCache { TodayOfflineCache.snapshot }
    private var request: String { "\(day):\(language):\(revision):\(cache.version)" }

    var body: some View {
        Section {
            if let snapshot, snapshot.request == request {
                let plan = snapshot.plan
                if snapshot.offline {
                    planText("dayPlan.offline").foregroundStyle(.secondary)
                    Button { revision += 1 } label: { planText("dayPlan.retry") }
                }
                if enabled, let lighterSuggestion, !snapshot.offline, plan.mode == nil, plan.plans.count == 1 {
                    VStack(alignment: .leading, spacing: 6) {
                        let evidence = lighterSuggestion.evidenceDay
                        workoutReflectionText("adaptive.suggest \(evidence)")
                        NavigationLink {
                            DayPlanAdjustmentView(currentMode: .lighter) { mode, reason in
                                save(mode, reason: reason, day: plan.day, accepting: lighterSuggestion, plan: plan)
                            }
                        } label: {
                            workoutReflectionText("adaptive.lighter").frame(minHeight: 44)
                        }
                        Button { dismiss(lighterSuggestion) } label: {
                            workoutReflectionText("adaptive.keep").frame(minHeight: 44)
                        }
                    }
                    .buttonStyle(.borderless)
                    .accessibilityIdentifier("adaptive-suggestion")
                }
                if enabled, let lastOutcome, !snapshot.offline, plan.mode == nil {
                    outcomeText(lastOutcome.day, lastOutcome.after)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("adaptive-last-outcome")
                }
                if plan.mode == .rest {
                    planText("dayPlan.rest")
                } else if plan.plans.isEmpty {
                    planText("dayPlan.empty").foregroundStyle(.secondary)
                } else {
                    if plan.mode == .lighter { planText("dayPlan.lighter").foregroundStyle(.secondary) }
                    ForEach(plan.plans) { workout in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(verbatim: workout.title).font(.headline)
                            if !workout.notes.isEmpty { Text(verbatim: workout.notes).foregroundStyle(.secondary) }
                            ForEach(workout.items) { item in
                                exercise(item)
                            }
                            Button {
                                start(plan, workout.id)
                            } label: {
                                planText("dayPlan.start").frame(minHeight: 44)
                            }
                            .buttonStyle(.borderless)
                            .accessibilityIdentifier("day-plan-start-\(workout.id)")
                        }
                    }
                }
                if !snapshot.offline {
                    NavigationLink {
                        DayPlanAdjustmentView(currentMode: plan.mode) { mode, reason in
                            save(mode, reason: reason, day: plan.day)
                        }
                    } label: { planText("dayPlan.adjust") }
                    .accessibilityIdentifier("day-plan-adjust")
                }
                if !snapshot.offline && plan.mode != nil {
                    Button { save(nil, reason: nil, day: plan.day) } label: { planText("dayPlan.restore") }
                        .accessibilityIdentifier("day-plan-restore")
                }
            } else if loadFailed {
                planText("dayPlan.loadFailed").foregroundStyle(.secondary)
                Button { revision += 1 } label: { planText("dayPlan.retry") }
            } else {
                ProgressView()
            }
            Toggle(isOn: $enabled) { workoutReflectionText("adaptive.enable") }
                .accessibilityIdentifier("adaptive-enable")
            if changeFailed { planText("dayPlan.saveFailed").foregroundStyle(.secondary) }
        } header: {
            planText("dayPlan.title")
        }
        .disabled(saving)
        .task(id: request) { await load(request) }
        .onChange(of: WorkoutReflectionStore.journal.revision(for: session)) { _, _ in
            if let snapshot { refreshSuggestion(snapshot.plan) }
        }
        .onChange(of: enabled) { _, _ in
            if let snapshot { refreshSuggestion(snapshot.plan) }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                date = Date()
                revision += 1
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
            date = Date()
        }
    }

    private func exercise(_ item: EffectiveDayPlan.Item) -> some View {
        let reps = item.repsMax.map { "\(item.reps)–\($0)" } ?? String(item.reps)
        return VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: item.exercise)
            planText("dayPlan.sets \(item.sets) \(reps)").foregroundStyle(.secondary)
            if let load = item.loadKg {
                planText("dayPlan.load \(number(load))").foregroundStyle(.secondary)
            }
            if let effort = item.rpeTarget {
                planText("dayPlan.effort \(number(effort))").foregroundStyle(.secondary)
            }
        }
        .font(.subheadline)
        .accessibilityElement(children: .combine)
    }

    private func load(_ selected: String) async {
        guard selected == request, account.session == session, !Task.isCancelled,
              let scope = TodaySnapshot.Scope(session: session, day: day, language: language) else { return }
        let sessionID = account.sessionID
        let version = cache.version
        loadFailed = false
        do {
            let result = try await ClubAPI(server: session.server)
                .effectiveDayPlan(day: scope.day, language: scope.language, session: session)
            guard !Task.isCancelled, account.sessionID == sessionID, selected == request else { return }
            try? cache.saveDayPlan(result, for: scope, version: version)
            snapshot = LoadedPlan(plan: result, request: selected, offline: false)
            if result.mode != .lighter {
                try? WorkoutReflectionStore.journal.withdraw(day: scope.day, session: session)
            }
            refreshSuggestion(result)
            loaded(result, false, lighterSuggestion != nil)
        } catch {
            guard !Task.isCancelled, account.sessionID == sessionID, selected == request else { return }
            if let connectionError = error as? URLError,
               [.notConnectedToInternet, .networkConnectionLost, .cannotFindHost, .cannotConnectToHost,
                .dnsLookupFailed, .timedOut, .dataNotAllowed].contains(connectionError.code),
               let saved = cache.loadDayPlan(scope) {
                snapshot = LoadedPlan(plan: saved, request: selected, offline: true)
                loaded(saved, true, false)
                return
            }
            snapshot = nil
            if error as? ClubError == .http(401) { try? account.expire(sessionID) }
            if error as? ClubError == .http(403), cache.loadDayPlan(scope) != nil { cache.invalidate(for: session) }
            loadFailed = true
        }
    }

    private func refreshSuggestion(_ plan: EffectiveDayPlan) {
        lighterSuggestion = nil
        lastOutcome = nil
        let journal = WorkoutReflectionStore.journal
        guard enabled, plan.mode == nil, plan.plans.count == 1, let workout = plan.plans.first,
              let history = try? journal.entries(for: session), let hidden = try? journal.dismissed(session: session),
              let taken = try? journal.accepted(session: session) else { return }
        let ids = workout.items.map(\.exerciseId)
        lastOutcome = AdaptiveWorkout.lastOutcome(planExerciseIDs: ids, day: plan.day, accepted: taken, history: history)
        // An unreadable draft shelf counts as active: never prompt over work in progress.
        let drafting: Bool
        do { drafting = try StrengthWorkoutStore.journal.shelf(for: session).draft != nil } catch { drafting = true }
        lighterSuggestion = AdaptiveWorkout.suggestion(planExerciseIDs: ids, day: plan.day, history: history,
                                                       dismissed: hidden, hasAdjustment: false, hasActiveDraft: drafting)
    }

    private func dismiss(_ suggestion: AdaptiveWorkout.Suggestion) {
        do {
            try WorkoutReflectionStore.journal.dismiss(suggestion.evidenceID, session: session)
            lighterSuggestion = nil
        } catch { changeFailed = true }
    }

    private func outcomeText(_ day: String, _ after: WorkoutReflection.After) -> Text {
        switch after {
        case .easy: workoutReflectionText("adaptive.outcome.easy \(day)")
        case .manageable: workoutReflectionText("adaptive.outcome.manageable \(day)")
        case .tooHard: workoutReflectionText("adaptive.outcome.tooHard \(day)")
        }
    }

    private func save(_ choice: EffectiveDayPlan.Mode?, reason: EffectiveDayPlan.Reason?, day selectedDay: String,
                      accepting evidence: AdaptiveWorkout.Suggestion? = nil, plan: EffectiveDayPlan? = nil) {
        guard !saving, account.session == session, choice == nil || reason != nil else { return }
        guard selectedDay == talosDay(Date()) else {
            date = Date()
            changeFailed = true
            return
        }
        if let evidence, let plan {
            guard let snapshot, snapshot.request == request, !snapshot.offline, snapshot.plan == plan else {
                changeFailed = true
                return
            }
            refreshSuggestion(plan)
            guard enabled, lighterSuggestion == evidence else { changeFailed = true; return }
        }
        let sessionID = account.sessionID
        saving = true
        changeFailed = false
        Task {
            defer {
                // A dropped reply can follow an accepted adjustment. Refresh before using the plan again.
                cache.invalidate(for: session)
                saving = false
            }
            let api = ClubAPI(server: session.server)
            do {
                if let choice, let reason {
                    try await api.adjustDayPlan(selectedDay, mode: choice, reason: reason, session: session)
                    if choice == .lighter, let evidence, let plan, plan.plans.count == 1, enabled,
                       account.sessionID == sessionID, account.session == session {
                        let ids = plan.plans[0].items.map(\.exerciseId)
                        try WorkoutReflectionStore.journal.accept(evidence.evidenceID, day: selectedDay,
                                                                   exerciseIDs: ids, session: session)
                        lighterSuggestion = nil
                    } else if choice == .rest {
                        try WorkoutReflectionStore.journal.withdraw(day: selectedDay, session: session)
                    }
                } else {
                    try await api.clearDayPlanAdjustment(selectedDay, session: session)
                    try WorkoutReflectionStore.journal.withdraw(day: selectedDay, session: session)
                }
            } catch {
                guard account.sessionID == sessionID else { return }
                if error as? ClubError == .http(401) { try? account.expire(sessionID) }
                changeFailed = true
            }
        }
    }

    private func number(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...2)).locale(locale))
    }
}

private struct DayPlanAdjustmentView: View {
    let save: (EffectiveDayPlan.Mode, EffectiveDayPlan.Reason) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var mode: EffectiveDayPlan.Mode?
    @State private var reason: EffectiveDayPlan.Reason?

    init(currentMode: EffectiveDayPlan.Mode?, save: @escaping (EffectiveDayPlan.Mode, EffectiveDayPlan.Reason) -> Void) {
        _mode = State(initialValue: currentMode)
        self.save = save
    }

    var body: some View {
        Form {
            Section {
                option("dayPlan.lighter", .lighter, selection: $mode)
                option("dayPlan.rest", .rest, selection: $mode)
            } header: { planText("dayPlan.choice") }
            Section {
                option("dayPlan.ill", .ill, selection: $reason)
                option("dayPlan.aches", .aches, selection: $reason)
                option("dayPlan.tired", .tired, selection: $reason)
                option("dayPlan.busy", .busy, selection: $reason)
            } header: { planText("dayPlan.reason") }
        }
        .navigationTitle(planText("dayPlan.adjust"))
        .navigationBarTitleDisplayMode(.inline)
        .privacySensitive()
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    if let mode, let reason {
                        save(mode, reason)
                        dismiss()
                    }
                } label: { planText("dayPlan.save") }
                .disabled(mode == nil || reason == nil)
                .accessibilityIdentifier("day-plan-save")
            }
        }
    }

    private func option<Value: Equatable>(_ title: LocalizedStringKey, _ option: Value,
                                          selection: Binding<Value?>) -> some View {
        let selected = selection.wrappedValue == option
        return Button {
            selection.wrappedValue = option
        } label: {
            HStack {
                planText(title)
                Spacer()
                if selected { Image(systemName: "checkmark").accessibilityHidden(true) }
            }
        }
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }
}

private func planText(_ key: LocalizedStringKey) -> Text {
    Text(key, tableName: "DayPlan")
}
