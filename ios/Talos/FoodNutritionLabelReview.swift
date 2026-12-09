import SwiftUI
import TalosCore

@MainActor
struct FoodNutritionLabelReview: View {
    let day: String
    let issue: LocalizedStringKey?
    let onSave: (String, FoodNutritionLabel.Portion) -> Void

    @Binding private var meal: NutritionDiary.Meal
    @Environment(\.locale) private var locale
    @State private var name = ""
    @State private var basis: FoodNutritionLabel.Basis?
    @State private var kcal: String
    @State private var protein: String
    @State private var carbs: String
    @State private var fat: String
    @State private var amount = ""
    @State private var failed = false

    init(day: String, reading: FoodNutritionLabel, meal: Binding<NutritionDiary.Meal>,
         issue: LocalizedStringKey?, onSave: @escaping (String, FoodNutritionLabel.Portion) -> Void) {
        self.day = day
        self.issue = issue
        self.onSave = onSave
        _meal = meal
        _basis = State(initialValue: reading.basis)
        _kcal = State(initialValue: Self.fieldValue(reading.kcal))
        _protein = State(initialValue: Self.fieldValue(reading.protein))
        _carbs = State(initialValue: Self.fieldValue(reading.carbs))
        _fat = State(initialValue: Self.fieldValue(reading.fat))
    }

    var body: some View {
        Form {
            Section {
                TextField(text: $name) { nutritionLabelText("foodNutritionLabel.name") }
                Picker(selection: $meal) {
                    ForEach(NutritionDiary.Meal.allCases) { meal in
                        Text(nutritionMealName(meal), tableName: "Nutrition").tag(meal)
                    }
                } label: { Text("nutrition.meal", tableName: "Nutrition") }
            } footer: {
                Text(verbatim: day).monospacedDigit()
            }
            Section {
                Picker(selection: $basis) {
                    nutritionLabelText("foodNutritionLabel.chooseBasis").tag(nil as FoodNutritionLabel.Basis?)
                    ForEach(FoodNutritionLabel.Basis.allCases) { basis in
                        nutritionLabelText(title(for: basis)).tag(Optional(basis))
                    }
                } label: { nutritionLabelText("foodNutritionLabel.basis") }
                number("foodNutritionLabel.kcal", text: $kcal)
                number("foodNutritionLabel.protein", text: $protein)
                number("foodNutritionLabel.carbs", text: $carbs)
                number("foodNutritionLabel.fat", text: $fat)
            } footer: {
                nutritionLabelText("foodNutritionLabel.checkValues")
            }
            Section {
                if let basis { number(amountTitle(for: basis), text: $amount) }
                if let portion {
                    LabeledContent {
                        Text(portion.kcal, format: .number.precision(.fractionLength(0...1))).monospacedDigit()
                    } label: { nutritionLabelText("foodNutritionLabel.kcal") }
                    total("foodNutritionLabel.protein", portion.protein)
                    total("foodNutritionLabel.carbs", portion.carbs)
                    total("foodNutritionLabel.fat", portion.fat)
                }
            } header: {
                nutritionLabelText("foodNutritionLabel.yourPortion")
            }
            Section {
                Button(action: save) { Text("nutrition.saveFood", tableName: "Nutrition") }
                if failed { nutritionLabelText("foodNutritionLabel.invalid").foregroundStyle(.secondary) }
                if let issue { Text(issue, tableName: "Nutrition").foregroundStyle(.secondary) }
            }
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private var portion: FoodNutritionLabel.Portion? {
        guard let amount = nutritionDecimal(amount) else { return nil }
        let label = FoodNutritionLabel(basis: basis, kcal: nutritionDecimal(kcal), protein: nutritionDecimal(protein),
                                       carbs: nutritionDecimal(carbs), fat: nutritionDecimal(fat))
        return label.portion(amount: amount)
    }

    private func save() {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, let basis, let amount = nutritionDecimal(amount), let portion else {
            failed = true
            return
        }
        let quantity = amount.formatted(.number.grouping(.never).precision(.fractionLength(0...4)).locale(locale))
        let suffix: String
        switch basis {
        case .per100Grams:
            suffix = String(localized: "foodNutritionLabel.gramsSuffix \(quantity)", table: "FoodNutritionLabel", locale: locale)
        case .per100Milliliters:
            suffix = String(localized: "foodNutritionLabel.volumeSuffix \(quantity)", table: "FoodNutritionLabel", locale: locale)
        case .perServing:
            suffix = String(localized: "foodNutritionLabel.servingsSuffix \(quantity)", table: "FoodNutritionLabel", locale: locale)
        }
        let truncated = String(String.UnicodeScalarView(name.unicodeScalars.prefix(max(1, 100 - suffix.unicodeScalars.count))))
        failed = false
        onSave(truncated + suffix, portion)
    }

    private static func fieldValue(_ value: Double?) -> String {
        value?.formatted(.number.grouping(.never).precision(.fractionLength(0...3))
            .locale(Locale(identifier: "en_US_POSIX"))) ?? ""
    }

    private func title(for basis: FoodNutritionLabel.Basis) -> LocalizedStringKey {
        switch basis {
        case .per100Grams: "foodNutritionLabel.per100Grams"
        case .per100Milliliters: "foodNutritionLabel.per100Milliliters"
        case .perServing: "foodNutritionLabel.perServing"
        }
    }

    private func amountTitle(for basis: FoodNutritionLabel.Basis) -> LocalizedStringKey {
        switch basis {
        case .per100Grams: "foodNutritionLabel.grams"
        case .per100Milliliters: "foodNutritionLabel.milliliters"
        case .perServing: "foodNutritionLabel.servings"
        }
    }

    private func number(_ label: LocalizedStringKey, text: Binding<String>) -> some View {
        TextField(text: text) { nutritionLabelText(label) }.keyboardType(.decimalPad)
    }

    private func total(_ label: LocalizedStringKey, _ value: Double) -> some View {
        LabeledContent {
            Text(value, format: .number.precision(.fractionLength(0...1))).monospacedDigit()
        } label: { nutritionLabelText(label) }
    }
}
