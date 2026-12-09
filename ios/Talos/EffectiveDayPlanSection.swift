import SwiftUI
import TalosCore

struct EffectiveDayPlanSection: View {
    let session: ClubSession
    let start: (EffectiveDayPlan, Int) -> Void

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
    @State private var showingAdjustment = false
    @State private var mode = EffectiveDayPlan.Mode.lighter
    @State private var reason = EffectiveDayPlan.Reason.tired
    @State private var revision = 0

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
                if !snapshot.offline && plan.mode != .rest && !plan.plans.isEmpty {
                    Button {
                        mode = .lighter
                        reason = .tired
                        showingAdjustment = true
                    } label: { planText("dayPlan.adjust") }
                    .accessibilityIdentifier("day-plan-adjust")
                }
                if !snapshot.offline && plan.mode != nil {
                    Button { save(nil) } label: { planText("dayPlan.restore") }
                        .accessibilityIdentifier("day-plan-restore")
                }
            } else if loadFailed {
                planText("dayPlan.loadFailed").foregroundStyle(.secondary)
                Button { revision += 1 } label: { planText("dayPlan.retry") }
            } else {
                ProgressView()
            }
            if changeFailed { planText("dayPlan.saveFailed").foregroundStyle(.secondary) }
        } header: {
            planText("dayPlan.title")
        }
        .disabled(saving)
        .task(id: request) { await load(request) }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                date = Date()
                revision += 1
            }
        }
        .sheet(isPresented: $showingAdjustment) {
            NavigationStack {
                Form {
                    Picker(selection: $mode) {
                        planText("dayPlan.lighter").tag(EffectiveDayPlan.Mode.lighter)
                        planText("dayPlan.rest").tag(EffectiveDayPlan.Mode.rest)
                    } label: { planText("dayPlan.choice") }
                    .accessibilityIdentifier("day-plan-mode")
                    Picker(selection: $reason) {
                        planText("dayPlan.ill").tag(EffectiveDayPlan.Reason.ill)
                        planText("dayPlan.aches").tag(EffectiveDayPlan.Reason.aches)
                        planText("dayPlan.tired").tag(EffectiveDayPlan.Reason.tired)
                        planText("dayPlan.busy").tag(EffectiveDayPlan.Reason.busy)
                    } label: { planText("dayPlan.reason") }
                }
                .navigationTitle(planText("dayPlan.adjust"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button { showingAdjustment = false } label: { planText("dayPlan.cancel") }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button {
                            showingAdjustment = false
                            save(mode)
                        } label: { planText("dayPlan.save") }
                        .accessibilityIdentifier("day-plan-save")
                    }
                }
            }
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
        } catch {
            guard !Task.isCancelled, account.sessionID == sessionID, selected == request else { return }
            if let connectionError = error as? URLError,
               [.notConnectedToInternet, .networkConnectionLost, .cannotFindHost, .cannotConnectToHost,
                .dnsLookupFailed, .timedOut, .dataNotAllowed].contains(connectionError.code),
               let saved = cache.loadDayPlan(scope) {
                snapshot = LoadedPlan(plan: saved, request: selected, offline: true)
                return
            }
            snapshot = nil
            if error as? ClubError == .http(401) { try? account.expire(sessionID) }
            if error as? ClubError == .http(403), cache.loadDayPlan(scope) != nil { cache.invalidate(for: session) }
            loadFailed = true
        }
    }

    private func save(_ choice: EffectiveDayPlan.Mode?) {
        guard !saving, account.session == session else { return }
        let selectedDay = day
        guard selectedDay == talosDay(Date()) else {
            date = Date()
            return
        }
        let sessionID = account.sessionID
        let selectedReason = reason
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
                if let choice {
                    try await api.adjustDayPlan(selectedDay, mode: choice, reason: selectedReason, session: session)
                } else {
                    try await api.clearDayPlanAdjustment(selectedDay, session: session)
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

    private func planText(_ key: LocalizedStringKey) -> Text {
        Text(key, tableName: "DayPlan")
    }
}
