import SwiftUI
import TalosCore

@MainActor
struct RepeatMealReview: View {
    let meal: NutritionDiary.RecentMeal
    let destination: String
    let confirm: () throws -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @State private var failed = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("nutrition.repeatDates \(athleteHistoryDate(meal.day, locale: locale)) \(athleteHistoryDate(destination, locale: locale))",
                         tableName: "Nutrition")
                    ForEach(meal.entries) { entry in
                        LabeledContent {
                            if let grams = entry.grams {
                                Text("nutrition.grams \(number(grams))", tableName: "Nutrition")
                            } else {
                                Text("nutrition.kcal \(number(entry.kcal))", tableName: "Nutrition")
                            }
                        } label: {
                            if let name = entry.name(in: locale.language.languageCode?.identifier ?? "en") {
                                Text(verbatim: name)
                            } else {
                                Text("nutrition.unnamedFood", tableName: "Nutrition")
                            }
                        }
                    }
                    if failed { Text("nutrition.copyStorage", tableName: "Nutrition").foregroundStyle(.secondary) }
                }
            }
            .navigationTitle(Text(nutritionMealName(meal.meal), tableName: "Nutrition"))
            .navigationBarTitleDisplayMode(.inline)
            .privacySensitive()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("common.cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        do { try confirm() }
                        catch is CancellationError { dismiss() }
                        catch { failed = true }
                    } label: { Text("nutrition.copyMeal", tableName: "Nutrition") }
                    .accessibilityIdentifier("nutrition-confirm-repeat")
                }
            }
        }
    }

    private func number(_ number: Double) -> String {
        number.formatted(.number.precision(.fractionLength(0...1)).locale(locale))
    }
}
