import SwiftUI
import TalosCore

@MainActor
struct NutritionPlanView: View {
    let onUpdate: () -> Void

    @Environment(ClubAccount.self) private var account

    var body: some View {
        Group {
            if let session = account.session, session.user.role == "athlete" {
                NutritionPlanContent(session: session, owner: account.sessionID, onUpdate: onUpdate)
                    .id(account.sessionID)
            }
        }
        .navigationTitle(nutritionPlanText("nutritionPlan.title"))
        .navigationBarTitleDisplayMode(.inline)
        .privacySensitive()
    }
}

@MainActor
private struct NutritionPlanContent: View {
    private struct CheckIn {
        let program: NutritionPlan.Coaching.Program
        let revision: Int
    }

    private enum Unit { case kg, kgWeek, kcal }

    let session: ClubSession
    let owner: UUID
    let onUpdate: () -> Void

    @Environment(ClubAccount.self) private var account
    @Environment(\.locale) private var locale
    @Environment(\.scenePhase) private var scenePhase
    @State private var plan: NutritionPlan?
    @State private var revision = 0
    @State private var loadID: UUID?
    @State private var failed = false
    @State private var editing = false
    @State private var confirmsCheckIn = false
    @State private var reviewedCheckIn: CheckIn?
    @State private var checkingIn: Task<Void, Never>?
    @State private var notice: LocalizedStringKey?

    var body: some View {
        List {
            if let notice { nutritionPlanText(notice).foregroundStyle(.secondary) }
            if failed {
                Section {
                    nutritionPlanText("nutritionPlan.loadFailed").foregroundStyle(.secondary)
                    Button { revision += 1 } label: { Text("common.retry") }
                }
            }
            if let plan {
                goalSection(plan)
                Section {
                    if let target = plan.activeTarget { NutritionTargetRows(target: target) }
                    else { nutritionPlanText("nutritionPlan.noTargets").foregroundStyle(.secondary) }
                } header: {
                    nutritionPlanText("nutritionPlan.targets")
                }
                coachingSection(plan)
            } else if !failed {
                ProgressView { nutritionPlanText("nutritionPlan.loading") }
            }
        }
        .task(id: revision) { await load(revision) }
        .refreshable { await load(revision) }
        .onDisappear { checkingIn?.cancel() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { revision += 1 }
        }
        .sheet(isPresented: $editing) {
            if let plan, account.sessionID == owner {
                NutritionPlanEditor(plan: plan, session: session, owner: owner) {
                    updated("nutritionPlan.saved")
                }
            }
        }
        .alert(nutritionPlanText("nutritionPlan.confirmCheckIn"), isPresented: $confirmsCheckIn,
               presenting: reviewedCheckIn) { selection in
            Button { checkIn(selection) } label: { nutritionPlanText("nutritionPlan.checkIn") }
            Button("common.cancel", role: .cancel) { reviewedCheckIn = nil }
        } message: { _ in
            nutritionPlanText("nutritionPlan.checkInNote")
        }
    }

    private func goalSection(_ plan: NutritionPlan) -> some View {
        Section {
            if let goal = plan.progress.goal {
                LabeledContent { nutritionPlanText(phaseTitle(goal.phase)) } label: { nutritionPlanText("nutritionPlan.phase") }
                if let weight = plan.progress.currentTrendKg { numberRow("nutritionPlan.currentTrend", weight, unit: .kg) }
                if let target = goal.targetWeightKg { numberRow("nutritionPlan.goalWeight", target, unit: .kg) }
                if let date = goal.endDate { dateRow("nutritionPlan.goalDate", date) }
                if let value = plan.progress.remainingKg { numberRow("nutritionPlan.remaining", abs(value), unit: .kg) }
                if let rate = plan.progress.trendKgWeek { numberRow("nutritionPlan.trendRate", rate, unit: .kgWeek) }
                if let date = plan.progress.projectedDate { dateRow("nutritionPlan.projected", date) }
                if let onTrack = plan.progress.onTrack {
                    nutritionPlanText(onTrack ? "nutritionPlan.onTrack" : "nutritionPlan.offTrack")
                }
            } else {
                nutritionPlanText("nutritionPlan.noGoal").foregroundStyle(.secondary)
            }
            Button { editing = true } label: {
                nutritionPlanText(plan.progress.goal == nil ? "nutritionPlan.setGoal" : "nutritionPlan.editGoal")
            }
            .accessibilityIdentifier("nutrition-plan-edit-goal")
            .disabled(checkingIn != nil || loadID != nil || failed)
        } header: { nutritionPlanText("nutritionPlan.goal") }
    }

    private func coachingSection(_ plan: NutritionPlan) -> some View {
        Section {
            if let program = plan.coaching.program {
                if let expires = program.expiresOn { dateRow("nutritionPlan.reviewDate", expires) }
                numberRow("nutritionPlan.expenditure", Double(program.expenditureKcal), unit: .kcal)
                if program.mode == "updating" || program.mode == "holding" {
                    nutritionPlanText(program.mode == "updating" ? "nutritionPlan.updating" : "nutritionPlan.holding")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                numberRow("nutritionPlan.plannedRate", program.rateKgWeek, unit: .kgWeek)
                if plan.coaching.guardrail == nil {
                    NutritionTargetRows(target: program.recommendation)
                    nutritionPlanText(plan.coaching.applied == true ? "nutritionPlan.applied" : "nutritionPlan.notApplied")
                        .foregroundStyle(.secondary)
                    Button {
                        reviewedCheckIn = CheckIn(program: program, revision: revision)
                        confirmsCheckIn = true
                    } label: { nutritionPlanText("nutritionPlan.checkIn") }
                    .disabled(checkingIn != nil || loadID != nil || failed)
                }
            } else if plan.coaching.guardrail == nil {
                nutritionPlanText("nutritionPlan.noProgram").foregroundStyle(.secondary)
            }
            if plan.coaching.guardrail != nil {
                nutritionPlanText("nutritionPlan.guardrail").foregroundStyle(.secondary)
                if plan.under18 && plan.progress.goal?.phase == .lose {
                    nutritionPlanText("nutritionPlan.guardrailYouth").foregroundStyle(.secondary)
                }
            }
            if checkingIn != nil { ProgressView { nutritionPlanText("nutritionPlan.saving") } }
        } header: {
            nutritionPlanText("nutritionPlan.coaching")
        } footer: {
            nutritionPlanText("nutritionPlan.coachingNote")
        }
    }

    private func dateRow(_ title: LocalizedStringKey, _ isoDay: String) -> some View {
        let style = Date.FormatStyle(date: .abbreviated, time: .omitted, locale: locale,
                                    calendar: Calendar(identifier: .gregorian), timeZone: .gmt)
        return LabeledContent {
            if let date = AthleteWeightHistory.date(isoDay) { Text(date, format: style) }
        } label: { nutritionPlanText(title) }
    }

    private func numberRow(_ title: LocalizedStringKey, _ number: Double, unit: Unit) -> some View {
        let value = number.formatted(.number.precision(.fractionLength(0...2)).locale(locale))
        return LabeledContent {
            switch unit {
            case .kg: nutritionPlanText("nutritionPlan.kg \(value)")
            case .kgWeek: nutritionPlanText("nutritionPlan.kgWeek \(value)")
            case .kcal: nutritionPlanText("nutritionPlan.kcal \(value)")
            }
        } label: { nutritionPlanText(title) }
    }

    private func load(_ expected: Int) async {
        guard account.sessionID == owner, revision == expected else { return }
        let id = UUID()
        loadID = id
        failed = false
        defer { if loadID == id { loadID = nil } }
        do {
            let value = try await ClubAPI(server: session.server).nutritionPlan(session: session)
            guard !Task.isCancelled, account.sessionID == owner, revision == expected, loadID == id else { return }
            plan = value
        } catch {
            guard !Task.isCancelled, account.sessionID == owner, revision == expected, loadID == id else { return }
            failed = true
            if let error = error as? ClubError, [.http(401), .http(403), .http(404)].contains(error) { plan = nil }
            if error as? ClubError == .http(401) { try? account.expire(owner) }
        }
    }

    private func checkIn(_ selection: CheckIn) {
        reviewedCheckIn = nil
        guard account.sessionID == owner, scenePhase == .active, checkingIn == nil else { return }
        guard selection.revision == revision, loadID == nil, !failed else {
            notice = "nutritionPlan.reviewAgain"
            return
        }
        notice = nil
        checkingIn = Task {
            defer { checkingIn = nil }
            do {
                try Task.checkCancellation()
                try await ClubAPI(server: session.server).checkInNutritionProgram(selection.program, session: session)
                TodayOfflineCache.snapshot.invalidate(for: session)
                guard !Task.isCancelled, account.sessionID == owner else { return }
                updated("nutritionPlan.checkedIn")
            } catch {
                guard !Task.isCancelled, account.sessionID == owner else { return }
                switch error as? ClubError {
                case .http(401): try? account.expire(owner)
                case .http(403): notice = "nutritionPlan.forbidden"
                case .http(422): notice = "nutritionPlan.checkInRejected"
                default:
                    notice = "nutritionPlan.unconfirmed"
                    revision += 1
                }
            }
        }
    }

    private func updated(_ status: LocalizedStringKey) {
        notice = status
        revision += 1
        onUpdate()
    }
}

struct NutritionTargetRows: View {
    let target: NutritionTarget
    @Environment(\.locale) private var locale

    var body: some View {
        LabeledContent {
            let amount = target.kcal.formatted(.number.locale(locale))
            nutritionPlanText("nutritionPlan.kcal \(amount)").monospacedDigit()
        } label: { Text("nutrition.energy", tableName: "Nutrition") }
        if let protein = target.proteinG { grams("nutrition.protein", protein) }
        if let carbs = target.carbsG { grams("nutrition.carbs", carbs) }
        if let fat = target.fatG { grams("nutrition.fat", fat) }
    }

    private func grams(_ key: LocalizedStringKey, _ value: Int) -> some View {
        LabeledContent {
            let amount = value.formatted(.number.locale(locale))
            Text("nutrition.grams \(amount)", tableName: "Nutrition").monospacedDigit()
        } label: { Text(key, tableName: "Nutrition") }
    }
}

func nutritionPlanText(_ key: LocalizedStringKey) -> Text { Text(key, tableName: "NutritionPlan") }

func phaseTitle(_ phase: NutritionPlan.Phase) -> LocalizedStringKey {
    switch phase {
    case .maintain: "nutritionPlan.maintain"
    case .lose: "nutritionPlan.lose"
    case .gain: "nutritionPlan.gain"
    }
}
