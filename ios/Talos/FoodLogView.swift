import CryptoKit
import SwiftUI
import TalosCore

@MainActor
struct FoodLogView: View {
    private struct Search: Equatable {
        let term: String
        let meal: NutritionDiary.Meal
        let offset: Int
        let revision: Int
    }

    private struct Pending: Codable {
        let write: NutritionDiary.FoodLogWrite
        let nameBg: String?
        let nameEn: String?
    }

    let day: String
    let onUpdate: () -> Void

    @Environment(ClubAccount.self) private var account
    @Environment(\.locale) private var locale
    @Environment(\.dismiss) private var dismiss
    @FocusState private var editingAmount: Bool
    @State private var query = ""
    @State private var term = ""
    @State private var meal: NutritionDiary.Meal = .breakfast
    @State private var offset = 0
    @State private var revision = 0
    @State private var loaded: Search?
    @State private var failed: Search?
    @State private var results: [NutritionDiary.Food] = []
    @State private var canLoadMore = false
    @State private var food: NutritionDiary.Food?
    @State private var servingLabel: String?
    @State private var amount = ""
    @State private var ready = false
    @State private var pending: Pending?
    @State private var saveTask: Task<Void, Never>?
    @State private var issue: LocalizedStringKey?
    @State private var confirmingDiscard = false

    private var language: String { locale.language.languageCode?.identifier ?? "en" }
    private var search: Search { Search(term: term, meal: meal, offset: offset, revision: revision) }
    private var matchingSearch: Bool {
        loaded?.term == term && (term.isEmpty ? loaded?.meal == meal : true)
    }

    var body: some View {
        NavigationStack {
            Group {
                if !ready {
                    Form {
                        if let issue {
                            label(issue)
                            Button { restore() } label: { label("nutrition.retry") }
                        } else {
                            ProgressView()
                        }
                    }
                } else if let pending {
                    pendingReview(pending)
                } else if let food {
                    foodReview(food)
                } else {
                    searchPage
                }
            }
            .navigationTitle(label(food == nil && pending == nil ? "nutrition.logFood" : "nutrition.reviewFood"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        if food != nil, pending == nil {
                            food = nil
                            issue = nil
                            offset = 0
                        } else {
                            dismiss()
                        }
                    } label: {
                        label(food != nil && pending == nil ? "nutrition.backToSearch" : "nutrition.close")
                    }
                    .disabled(saveTask != nil)
                }
                ToolbarItem(placement: .keyboard) {
                    Button { editingAmount = false } label: { label("nutrition.done") }
                }
            }
        }
        .task(id: account.sessionID) { restore() }
        .interactiveDismissDisabled(saveTask != nil)
        .onDisappear { saveTask?.cancel() }
    }

    private var searchPage: some View {
        let current = search
        return Group {
            List {
                if let issue {
                    Section { label(issue).foregroundStyle(.secondary) }
                }
                Section {
                    mealPicker
                } footer: {
                    Text(verbatim: day).monospacedDigit()
                }
                Section {
                    if matchingSearch {
                        ForEach(results) { result in
                            Button { choose(result) } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    foodName(result)
                                        .foregroundStyle(.primary)
                                    foodDetail(result)
                                }
                                .accessibilityElement(children: .combine)
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                .contentShape(Rectangle())
                            }
                        }
                    }
                    if failed == search {
                        label("nutrition.searchFailed")
                        Button { revision += 1 } label: { label("nutrition.retry") }
                    } else if loaded != search {
                        ProgressView { label("nutrition.searching") }
                    } else if results.isEmpty {
                        label(term.isEmpty ? "nutrition.noRecent" : "nutrition.noResults")
                            .foregroundStyle(.secondary)
                    } else if canLoadMore {
                        Button { offset += 20 } label: { label("nutrition.moreResults") }
                    }
                } header: {
                    label(term.isEmpty ? "nutrition.recentFoods" : "nutrition.searchResults")
                }
            }
            .searchable(text: $query, prompt: label("nutrition.searchFoods"))
            .onSubmit(of: .search) { submitSearch() }
            .onChange(of: query) { _, value in
                if value.isEmpty, !term.isEmpty { submitSearch() }
            }
            .task(id: current) { await find(current) }
        }
    }

    private var mealPicker: some View {
        Picker(selection: $meal) {
            ForEach(NutritionDiary.Meal.allCases) { choice in
                label(nutritionMealName(choice)).tag(choice)
            }
        } label: {
            label("nutrition.meal")
        }
    }

    private func foodReview(_ food: NutritionDiary.Food) -> some View {
        let serving = food.portions.first { $0.label == servingLabel }
        let grams = parsedAmount.map { $0 * (serving?.grams ?? 1) }
        return Form {
            Section {
                foodName(food).font(.headline)
                foodDetail(food)
            }
            Section {
                if !food.portions.isEmpty {
                    Picker(selection: $servingLabel) {
                        label("nutrition.servingGrams").tag(nil as String?)
                        ForEach(food.portions) { option in
                            servingName(option).tag(Optional(option.id))
                        }
                    } label: {
                        label("nutrition.serving")
                    }
                    .onChange(of: servingLabel) { oldValue, newValue in
                        let previous = food.portions.first { $0.label == oldValue }
                        if newValue == nil {
                            amount = number((parsedAmount ?? 1) * (previous?.grams ?? 100), precision: 4)
                        } else if oldValue == nil {
                            amount = "1"
                        }
                    }
                }
                TextField(text: $amount) {
                    label(servingLabel == nil ? "nutrition.servingGrams" : "nutrition.quantity")
                }
                .keyboardType(.decimalPad)
                .focused($editingAmount)
                mealPicker
            } footer: {
                Text(verbatim: day).monospacedDigit()
            }
            if let grams, grams > 0, grams <= 5_000 {
                Section {
                    macroRow("nutrition.servingGrams", value: grams)
                    LabeledContent {
                        label("nutrition.kcal \(number(food.kcal * grams / 100))").monospacedDigit()
                    } label: {
                        label("nutrition.energy")
                    }
                    macroRow("nutrition.protein", value: food.proteinG * grams / 100)
                    macroRow("nutrition.carbs", value: food.carbsG * grams / 100)
                    macroRow("nutrition.fat", value: food.fatG * grams / 100)
                } header: {
                    label("nutrition.portionTotals")
                }
            }
            Section {
                Button {
                    if let parsedAmount {
                        prepare(food: food, amount: parsedAmount, serving: serving)
                    }
                } label: {
                    label("nutrition.saveFood")
                }
                .disabled(parsedAmount == nil)
                if let issue { label(issue).foregroundStyle(.secondary) }
            }
        }
    }

    private func pendingReview(_ entry: Pending) -> some View {
        Form {
            Section {
                let name = language == "bg" ? entry.nameBg : entry.nameEn
                (name.map { Text(verbatim: $0) } ?? label("nutrition.unnamedFood"))
                    .font(.headline)
                label(nutritionMealName(entry.write.meal))
                label("nutrition.grams \(number(entry.write.grams))")
                Text(verbatim: entry.write.day).monospacedDigit()
            }
            Section {
                if saveTask != nil {
                    ProgressView { label("nutrition.savingFood") }
                } else {
                    Button { send(entry) } label: { label("nutrition.retrySave") }
                    Button(role: .destructive) {
                        confirmingDiscard = true
                    } label: {
                        label("nutrition.discardPending")
                    }
                }
            } footer: {
                label(issue ?? "nutrition.pendingFood")
            }
        }
        .confirmationDialog(label("nutrition.discardConfirm"), isPresented: $confirmingDiscard,
                            titleVisibility: .visible) {
            Button(role: .destructive) {
                guard let session = account.session else { return }
                do {
                    try removePending(entry, for: session)
                    pending = nil
                    food = nil
                    issue = nil
                    onUpdate()
                } catch {
                    issue = "nutrition.pendingStorageError"
                }
            } label: { label("nutrition.discardPending") }
            Button(role: .cancel) {} label: { label("nutrition.close") }
        } message: {
            label("nutrition.discardDetail")
        }
    }

    private func macroRow(_ title: LocalizedStringKey, value: Double) -> some View {
        LabeledContent {
            label("nutrition.grams \(number(value))").monospacedDigit()
        } label: {
            label(title)
        }
    }

    private func foodName(_ food: NutritionDiary.Food) -> Text {
        food.name(in: language).map { Text(verbatim: $0) } ?? label("nutrition.unnamedFood")
    }

    private func foodDetail(_ food: NutritionDiary.Food) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            if let brand = food.brand, !brand.isEmpty {
                Text(verbatim: brand)
            }
            label("nutrition.perHundred \(number(food.kcal))")
            if food.source == "Open Food Facts" {
                Text(verbatim: "Open Food Facts")
            } else if food.source == "recipe" {
                label("nutrition.sourceRecipe")
            } else if food.ownerId == account.session?.user.id, food.ownerId != nil {
                label("nutrition.sourcePrivate")
            } else if food.clubId != nil {
                label("nutrition.sourceClub")
            } else {
                label("nutrition.sourceCatalog")
            }
        }
        .font(.subheadline)
        .foregroundStyle(.secondary)
    }

    private func servingName(_ serving: NutritionDiary.Food.Serving) -> Text {
        let grams = number(serving.grams)
        if serving.label == "100 g" {
            return label("nutrition.grams \(grams)")
        }
        if serving.label == "recipe" || serving.unit == "recipe" {
            return label("nutrition.recipeServing \(grams)")
        }
        if serving.label == "serving" || serving.unit == "serving" ||
            (language == "bg" && serving.label.range(of: "[A-Za-z]", options: .regularExpression) != nil) {
            return label("nutrition.namedServing \(grams)")
        }
        return Text(verbatim: serving.label) + Text(verbatim: " · ") + label("nutrition.grams \(grams)")
    }

    private func label(_ key: LocalizedStringKey) -> Text { Text(key, tableName: "Nutrition") }

    private func number(_ number: Double, precision: Int = 1) -> String {
        number.formatted(.number.grouping(.never).precision(.fractionLength(0...precision)).locale(locale))
    }

    private var parsedAmount: Double? {
        let cleaned = amount.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: ".")
        guard cleaned.allSatisfy({ "0123456789.".contains($0) }),
              let value = Double(cleaned), value.isFinite, value > 0 else { return nil }
        return value
    }

    private func choose(_ candidate: NutritionDiary.Food) {
        let servings = candidate.portions
        let previous = candidate.lastServingLabel.flatMap { saved in servings.first { $0.label == saved } }
        let portion = previous ?? servings.first { $0.label != "100 g" } ?? servings.first
        if let priorGrams = candidate.lastGrams, candidate.lastServingLabel == nil {
            servingLabel = nil
            amount = number(priorGrams, precision: 4)
        } else {
            servingLabel = portion?.label
            amount = number(previous != nil ? candidate.lastQuantity ?? 1 : portion == nil ? 100 : 1, precision: 4)
        }
        food = candidate
        issue = nil
    }

    private func submitSearch() {
        term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        offset = 0
        revision += 1
    }

    private func find(_ selected: Search) async {
        guard !Task.isCancelled, search == selected, let session = account.session else { return }
        let sessionID = account.sessionID
        do {
            let page = try await ClubAPI(server: session.server).foods(query: selected.term, meal: selected.meal,
                                                                       offset: selected.offset, session: session)
            guard !Task.isCancelled, search == selected, sessionID == account.sessionID else { return }
            let existing = selected.offset == 0 ? [] : results
            let identifiers = Set(existing.map(\.id))
            let added = page.filter { !identifiers.contains($0.id) }
            results = existing + added
            loaded = selected
            failed = nil
            canLoadMore = !selected.term.isEmpty && page.count == 20 && !added.isEmpty
        } catch {
            guard !Task.isCancelled, search == selected, sessionID == account.sessionID else { return }
            if error as? ClubError == .http(401) { try? account.expire(sessionID) }
            failed = selected
        }
    }

    private func prepare(food: NutritionDiary.Food, amount: Double, serving: NutritionDiary.Food.Serving?) {
        guard pending == nil, saveTask == nil, let session = account.session else { return }
        guard let write = NutritionDiary.FoodLogWrite(day: day, meal: meal, food: food, amount: amount,
                                                      serving: serving) else {
            issue = "nutrition.invalidPortion"
            return
        }
        let entry = Pending(write: write, nameBg: food.name(in: "bg"), nameEn: food.name(in: "en"))
        do {
            let file = try pendingFile(for: session)
            if let existing = try readPending(file) {
                pending = existing
                issue = nil
                return
            }
            try JSONEncoder().encode(entry).write(to: file, options: [.atomic, .completeFileProtection])
            editingAmount = false
            pending = entry
            send(entry)
        } catch {
            issue = "nutrition.pendingStorageError"
        }
    }

    private func send(_ entry: Pending) {
        guard saveTask == nil, let session = account.session else { return }
        do {
            let current = try readPending(pendingFile(for: session))
            guard current?.write.submissionID == entry.write.submissionID else {
                pending = current
                return
            }
        } catch {
            issue = "nutrition.pendingStorageError"
            return
        }
        let sessionID = account.sessionID
        issue = nil
        saveTask = Task {
            defer { saveTask = nil }
            do {
                try await ClubAPI(server: session.server).logFood(entry.write, session: session)
                guard !Task.isCancelled, sessionID == account.sessionID else { return }
                try removePending(entry, for: session)
                pending = nil
                onUpdate()
                dismiss()
            } catch {
                guard !Task.isCancelled, sessionID == account.sessionID else { return }
                switch error as? ClubError {
                case .erasedClientID:
                    do {
                        try removePending(entry, for: session)
                        pending = nil
                        food = nil
                        issue = "nutrition.erasedFood"
                        onUpdate()
                    } catch {
                        issue = "nutrition.pendingStorageError"
                    }
                case .http(401):
                    try? account.expire(sessionID)
                case .http(403):
                    issue = "nutrition.saveForbidden"
                case .http(422):
                    issue = "nutrition.saveInvalid"
                default:
                    issue = "nutrition.saveUnconfirmed"
                }
            }
        }
    }

    private func restore() {
        guard let session = account.session else { return }
        do {
            let file = try pendingFile(for: session)
            pending = try readPending(file)
            issue = nil
            ready = true
        } catch {
            ready = false
            issue = "nutrition.pendingStorageError"
        }
    }

    private func pendingFile(for session: ClubSession) throws -> URL {
        var directory = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                     appropriateFor: nil, create: true)
            .appendingPathComponent("PendingFoodLogs", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try directory.setResourceValues(values)
        let digest = SHA256.hash(data: Data(session.owner.utf8)).map { String(format: "%02x", $0) }.joined()
        return directory.appendingPathComponent(digest).appendingPathExtension("json")
    }

    private func readPending(_ file: URL) throws -> Pending? {
        do {
            return try JSONDecoder().decode(Pending.self, from: Data(contentsOf: file))
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return nil
        }
    }

    private func removePending(_ completed: Pending, for session: ClubSession) throws {
        let file = try pendingFile(for: session)
        guard try readPending(file)?.write.submissionID == completed.write.submissionID else { return }
        try FileManager.default.removeItem(at: file)
    }
}
