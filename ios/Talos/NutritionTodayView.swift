import Combine
import SwiftUI
import TalosCore

struct NutritionTodayView: View {
    private struct Request: Equatable {
        let sessionID: UUID
        let day: String
        let revision: Int
    }

    @Environment(ClubAccount.self) private var account
    @Environment(\.locale) private var locale
    @Environment(\.scenePhase) private var scenePhase
    @State private var today = Calendar.current.startOfDay(for: .now)
    @State private var selectedDate: Date?
    @State private var revision = 0
    @State private var failed: Request?
    @State private var loaded: (request: Request, diary: NutritionDiary)?
    @State private var loggingDay: LoggingDay?

    private struct LoggingDay: Identifiable {
        let id: String
    }

    private var date: Date { selectedDate ?? today }

    private var request: Request {
        Request(sessionID: account.sessionID, day: talosDay(date), revision: revision)
    }

    var body: some View {
        let current = request
        List {
            dateControls

            if let loaded, loaded.request.sessionID == current.sessionID,
               loaded.request.day == current.day, failed != current {
                diaryRows(loaded.diary)
            } else if failed == current {
                Section {
                    label("nutrition.loadError").foregroundStyle(.secondary)
                    Button { revision += 1 } label: { label("nutrition.retry") }
                }
            } else {
                Section {
                    ProgressView { label("nutrition.loading") }
                }
            }
        }
        .onChange(of: PendingFoodLogs.queue.serverRevision(for: account.session)) { _, _ in
            loaded = nil
            revision += 1
        }
        .task(id: current) { await load(current) }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { updateToday() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
            updateToday()
        }
        .sheet(item: $loggingDay) { selected in
            FoodLogView(day: selected.id) {
                loaded = nil
                revision += 1
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { revision += 1 } label: { Image(systemName: "arrow.clockwise") }
                    .accessibilityLabel(label("nutrition.refresh"))
            }
        }
    }

    private var dateControls: some View {
        Section {
            DatePicker(selection: Binding(get: { date }, set: selectDate), in: ...today, displayedComponents: .date) {
                label("nutrition.date")
            }
            HStack {
                dateButton("nutrition.previousDay", icon: "chevron.backward", offset: -1)
                Spacer()
                dateButton("nutrition.nextDay", icon: "chevron.forward", offset: 1)
                    .disabled(selectedDate == nil)
            }
            if selectedDate != nil {
                Button { selectedDate = nil } label: { label("nutrition.backToday") }
            }
            Button {
                loggingDay = LoggingDay(id: request.day)
            } label: {
                Label {
                    label("nutrition.logFood")
                } icon: {
                    Image(systemName: "plus.circle")
                }
            }
        }
    }

    private func dateButton(_ title: LocalizedStringKey, icon: String, offset: Int) -> some View {
        Button {
            if let stepped = Calendar.current.date(byAdding: .day, value: offset, to: date) {
                selectDate(stepped)
            }
        } label: {
            Image(systemName: icon)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(label(title))
    }

    private func selectDate(_ newDate: Date) {
        let startsAt = Calendar.current.startOfDay(for: newDate)
        selectedDate = startsAt < today ? startsAt : nil
    }

    private func updateToday() {
        let newToday = Calendar.current.startOfDay(for: .now)
        guard today != newToday else { return }
        today = newToday
        if let selectedDate { selectDate(selectedDate) }
    }

    @ViewBuilder
    private func diaryRows(_ diary: NutritionDiary) -> some View {
        Section {
            if diary.meals.isEmpty {
                label("nutrition.emptyDay")
                    .foregroundStyle(.secondary)
            } else {
                let totals = diary.summary.totals
                valueRow("nutrition.energy", calories(totals.kcal))
                valueRow("nutrition.protein", grams(totals.proteinG))
                valueRow("nutrition.carbs", grams(totals.carbsG))
                valueRow("nutrition.fat", grams(totals.fatG))
            }
        } header: {
            label("nutrition.loggedTotals")
        }

        ForEach(NutritionDiary.Meal.allCases) { meal in
            let entries = diary.meals[meal, default: []]
            Section {
                if entries.isEmpty {
                    label("nutrition.emptyMeal").foregroundStyle(.secondary)
                } else {
                    ForEach(entries, content: entryRow)
                }
            } header: {
                mealHeading(meal, kcal: entries.isEmpty ? nil : diary.summary.byMealKcal[meal.rawValue])
            }
        }
    }

    private func mealHeading(_ meal: NutritionDiary.Meal, kcal: Double?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            label(nutritionMealName(meal))
            if let kcal { calories(kcal).monospacedDigit() }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private func entryRow(_ entry: NutritionDiary.Entry) -> some View {
        let name = entry.name(in: locale.language.languageCode?.identifier ?? "en")
        return LabeledContent {
            calories(entry.kcal).monospacedDigit()
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                name.map { Text(verbatim: $0) } ?? label("nutrition.quickEntry")
                if let amount = entry.grams {
                    grams(amount).foregroundStyle(.secondary)
                } else if name != nil {
                    label("nutrition.quickEntry").foregroundStyle(.secondary)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func valueRow(_ title: LocalizedStringKey, _ reading: Text) -> some View {
        LabeledContent {
            reading.monospacedDigit()
        } label: {
            label(title)
        }
    }

    private func label(_ key: LocalizedStringKey) -> Text {
        Text(key, tableName: "Nutrition")
    }

    private func calories(_ amount: Double) -> Text { label("nutrition.kcal \(number(amount))") }
    private func grams(_ amount: Double) -> Text { label("nutrition.grams \(number(amount))") }

    private func number(_ amount: Double) -> String {
        amount.formatted(.number.precision(.fractionLength(0...1)).locale(locale))
    }

    private func load(_ selected: Request) async {
        guard request == selected, let session = account.session else { return }
        do {
            let diary = try await ClubAPI(server: session.server).nutritionDiary(day: selected.day, session: session)
            guard !Task.isCancelled, request == selected else { return }
            loaded = (selected, diary)
            failed = nil
        } catch {
            guard !Task.isCancelled, request == selected else { return }
            if error as? ClubError == .http(401) { try? account.expire(selected.sessionID) }
            loaded = nil
            failed = selected
        }
    }
}

func nutritionMealName(_ meal: NutritionDiary.Meal) -> LocalizedStringKey {
    switch meal {
    case .breakfast: "nutrition.breakfast"
    case .lunch: "nutrition.lunch"
    case .dinner: "nutrition.dinner"
    case .snack: "nutrition.snack"
    }
}
