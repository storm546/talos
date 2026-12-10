import SwiftUI
import TalosCore

@MainActor
struct NutritionPlanEditor: View {
    let plan: NutritionPlan
    let session: ClubSession
    let owner: UUID
    let onSave: () -> Void

    @Environment(ClubAccount.self) private var account
    @Environment(\.locale) private var locale
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var phase: NutritionPlan.Phase
    @State private var target: String
    @State private var end: Date
    @State private var protein: String
    @State private var fat: String
    @State private var saving: Task<Void, Never>?
    @State private var issue: LocalizedStringKey?

    init(plan: NutritionPlan, session: ClubSession, owner: UUID, onSave: @escaping () -> Void) {
        self.plan = plan
        self.session = session
        self.owner = owner
        self.onSave = onSave
        let goal = plan.progress.goal
        _phase = State(initialValue: goal?.phase ?? .maintain)
        _target = State(initialValue: goal?.targetWeightKg.map { String($0) } ?? "")
        let future = Calendar.current.date(byAdding: .weekOfYear, value: 8, to: .now) ?? .now
        let stored = goal?.endDate.flatMap { AthleteWeightHistory.date($0, timeZone: .current) }
        _end = State(initialValue: max(stored ?? future, Self.minimumDate()))
        let recommendation = plan.coaching.program?.recommendation
        _protein = State(initialValue: (recommendation?.proteinG ?? plan.activeTarget?.proteinG).map { String($0) } ?? "")
        _fat = State(initialValue: (recommendation?.fatG ?? plan.activeTarget?.fatG).map { String($0) } ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker(selection: $phase) {
                        ForEach(NutritionPlan.Phase.allCases) { phase in nutritionPlanText(phaseTitle(phase)).tag(phase) }
                    } label: { nutritionPlanText("nutritionPlan.phase") }
                    if phase != .maintain {
                        number("nutritionPlan.targetInput", text: $target, id: "nutrition-goal-weight")
                        DatePicker(selection: $end, in: Self.minimumDate()..., displayedComponents: .date) {
                            nutritionPlanText("nutritionPlan.goalDate")
                        }
                    }
                } header: {
                    nutritionPlanText("nutritionPlan.goal")
                } footer: {
                    if plan.under18 && phase == .lose { nutritionPlanText("nutritionPlan.guardrailYouth") }
                }
                .disabled(saving != nil)
                Section {
                    number("nutritionPlan.proteinInput", text: $protein, id: "nutrition-goal-protein")
                    number("nutritionPlan.fatInput", text: $fat, id: "nutrition-goal-fat")
                } footer: {
                    nutritionPlanText("nutritionPlan.coachingNote")
                }
                .disabled(saving != nil)
                Section {
                    Button(action: save) { nutritionPlanText("nutritionPlan.saveGoal") }
                        .disabled(saving != nil)
                        .accessibilityIdentifier("nutrition-plan-save-goal")
                    if saving != nil { ProgressView { nutritionPlanText("nutritionPlan.saving") } }
                    if let issue { nutritionPlanText(issue).foregroundStyle(.secondary) }
                } footer: {
                    nutritionPlanText("nutritionPlan.saveNote")
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(nutritionPlanText("nutritionPlan.editTitle"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("common.cancel") { dismiss() }.disabled(saving != nil)
                }
            }
        }
        .privacySensitive()
        .interactiveDismissDisabled(saving != nil)
        .onDisappear { saving?.cancel() }
    }

    private static func minimumDate() -> Date {
        AthleteWeightHistory.date(NutritionPlan.GoalWrite.firstGoalDay(), timeZone: .current) ?? .now
    }

    private func number(_ key: LocalizedStringKey, text: Binding<String>, id: String) -> some View {
        TextField(text: text) { nutritionPlanText(key) }
            .keyboardType(.decimalPad)
            .accessibilityIdentifier(id)
    }

    private func makeWrite() -> NutritionPlan.GoalWrite? {
        guard let protein = nutritionDecimal(protein), let fat = nutritionDecimal(fat),
              [protein, fat].allSatisfy({ (0...500).contains($0) }) else {
            issue = "nutritionPlan.invalidMacros"
            return nil
        }
        if phase == .maintain {
            return .init(phase: phase, targetKg: nil, endDate: nil, protein: protein, fat: fat)
        }
        guard let kg = HealthWeightWrite.parseKilograms(target, locale: locale) else {
            issue = "nutritionPlan.invalidWeight"
            return nil
        }
        if let trend = plan.progress.currentTrendKg, (phase == .lose ? kg >= trend : kg <= trend) {
            issue = "nutritionPlan.invalidDirection"
            return nil
        }
        guard let write = NutritionPlan.GoalWrite(phase: phase, targetKg: kg, endDate: talosDay(end),
                                                protein: protein, fat: fat) else {
            issue = "nutritionPlan.invalidDate"
            return nil
        }
        return write
    }

    private func save() {
        guard saving == nil, scenePhase == .active, account.sessionID == owner, let write = makeWrite() else { return }
        issue = nil
        saving = Task {
            defer { saving = nil }
            do {
                try Task.checkCancellation()
                try await ClubAPI(server: session.server).saveNutritionGoal(write, session: session)
                TodayOfflineCache.snapshot.invalidate(for: session)
                guard !Task.isCancelled, account.sessionID == owner else { return }
                onSave()
                dismiss()
            } catch {
                guard !Task.isCancelled, account.sessionID == owner else { return }
                switch error as? ClubError {
                case .http(401): try? account.expire(owner)
                case .http(403): issue = "nutritionPlan.forbidden"
                case .http(422): issue = "nutritionPlan.goalRejected"
                default: issue = "nutritionPlan.unconfirmed"
                }
            }
        }
    }
}
