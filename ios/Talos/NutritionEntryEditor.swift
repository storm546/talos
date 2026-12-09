import SwiftUI
import TalosCore

@MainActor
struct NutritionEntryEditor: View {
    let entry: NutritionDiary.Entry
    let owner: UUID
    let didSave: () -> Void

    @Environment(ClubAccount.self) private var account
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @State private var meal: NutritionDiary.Meal
    @State private var grams = ""
    @State private var name = ""
    @State private var kcal = ""
    @State private var protein = ""
    @State private var carbs = ""
    @State private var fat = ""
    @State private var saving: Task<Void, Never>?
    @State private var issue: LocalizedStringKey?

    init(entry: NutritionDiary.Entry, owner: UUID, didSave: @escaping () -> Void) {
        self.entry = entry
        self.owner = owner
        self.didSave = didSave
        _meal = State(initialValue: entry.meal)
    }

    var body: some View {
        NavigationStack {
            Form {
                Picker(selection: $meal) {
                    ForEach(NutritionDiary.Meal.allCases) { slot in label(nutritionMealName(slot)).tag(slot) }
                } label: {
                    label("nutrition.meal")
                }
                if entry.grams != nil {
                    if let food = entry.name(in: locale.language.languageCode?.identifier ?? "en") { Text(verbatim: food) }
                    number("nutrition.editGrams", value: $grams)
                } else {
                    TextField(text: $name) { label("nutrition.quickName") }
                    number("nutrition.energy", value: $kcal)
                    number("nutrition.protein", value: $protein)
                    number("nutrition.carbs", value: $carbs)
                    number("nutrition.fat", value: $fat)
                }
                if let issue { label(issue).foregroundStyle(.secondary) }
                if saving != nil { ProgressView { label("nutrition.updatingDiary") } }
            }
            .navigationTitle(label("nutrition.editEntry"))
            .navigationBarTitleDisplayMode(.inline)
            .privacySensitive()
            .disabled(saving != nil)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("common.cancel") { dismiss() }.disabled(saving != nil)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(action: save) { label("nutrition.saveFood") }
                        .disabled(saving != nil)
                        .accessibilityIdentifier("nutrition-save-entry-edit")
                }
            }
        }
        .onAppear(perform: prefill)
        .interactiveDismissDisabled(saving != nil)
        .onDisappear { saving?.cancel() }
    }

    private func number(_ key: LocalizedStringKey, value: Binding<String>) -> some View {
        TextField(text: value) { label(key) }.keyboardType(.decimalPad)
    }

    private func prefill() {
        let format = FloatingPointFormatStyle<Double>.number.grouping(.never).precision(.fractionLength(0...15)).locale(locale)
        grams = entry.grams?.formatted(format) ?? ""
        name = entry.label ?? entry.name(in: locale.language.languageCode?.identifier ?? "en") ?? ""
        kcal = entry.kcal.formatted(format)
        protein = entry.proteinG?.formatted(format) ?? ""
        carbs = entry.carbsG?.formatted(format) ?? ""
        fat = entry.fatG?.formatted(format) ?? ""
    }

    private func save() {
        guard account.sessionID == owner, saving == nil, let session = account.session else { return }
        guard let change = NutritionDiary.EntryEdit(entry: entry, meal: meal, grams: nutritionDecimal(grams), label: name,
            kcal: nutritionDecimal(kcal), protein: nutritionDecimal(protein, emptyValue: 0),
            carbs: nutritionDecimal(carbs, emptyValue: 0), fat: nutritionDecimal(fat, emptyValue: 0)) else {
            issue = "nutrition.invalidEdit"
            return
        }
        issue = nil
        saving = Task {
            defer { saving = nil }
            do {
                try await ClubAPI(server: session.server).editNutritionEntry(entry, change: change, session: session)
                TodayOfflineCache.snapshot.invalidate(for: session)
                guard !Task.isCancelled, account.sessionID == owner else { return }
                didSave()
                dismiss()
            } catch {
                guard !Task.isCancelled, account.sessionID == owner else { return }
                switch error as? ClubError {
                case .http(401): try? account.expire(owner)
                case .http(403): issue = "nutrition.editForbidden"
                case .http(404): issue = "nutrition.entryGone"
                default: issue = "nutrition.editFailed"
                }
            }
        }
    }

    private func label(_ key: LocalizedStringKey) -> Text { Text(key, tableName: "Nutrition") }
}
