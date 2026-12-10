import SwiftUI
import TalosCore

@MainActor
struct FoodLogView: View {
    enum Entry {
        case search, quickAdd, food(NutritionDiary.Food), nutritionLabel(FoodNutritionLabel)
    }

    private struct Search: Equatable {
        let term: String
        let meal: NutritionDiary.Meal
        let offset: Int
        let revision: Int
    }

    let day: String
    let onUpdate: () -> Void
    private let entry: Entry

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
    @State private var loadedOwner: UUID?
    @State private var queueEntries: [FoodLogQueue.Entry] = []
    @State private var showingQueue = false
    @State private var showingQuickAdd = false
    @State private var nutritionLabel: FoodNutritionLabel?
    @State private var quickName = ""
    @State private var quickKcal = ""
    @State private var quickProtein = ""
    @State private var quickCarbs = ""
    @State private var quickFat = ""
    @State private var saveTask: Task<Void, Never>?
    @State private var issue: LocalizedStringKey?
    @State private var discardEntry: FoodLogQueue.Entry?
    @State private var confirmingDiscard = false
    @State private var refreshedServerRevision = 0
    @State private var openedEntry = false

    init(day: String, entry: Entry = .search, onUpdate: @escaping () -> Void) {
        self.day = day
        self.entry = entry
        self.onUpdate = onUpdate
        _meal = State(initialValue: NutritionDiary.Meal.suggested(for: day))
    }

    private var queue: FoodLogQueue { PendingFoodLogs.queue }
    private var ready: Bool { loadedOwner == account.sessionID }
    private var showingEditor: Bool { food != nil || showingQuickAdd || nutritionLabel != nil }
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
                } else if showingQueue {
                    queueReview
                } else if showingQuickAdd {
                    quickAddForm
                } else if let nutritionLabel {
                    FoodNutritionLabelReview(day: day, reading: nutritionLabel, meal: $meal,
                                             issue: issue, onSave: saveLabel)
                } else if let food {
                    foodReview(food)
                } else {
                    searchPage
                }
            }
            .navigationTitle(nutritionLabel == nil ? label(title) : nutritionLabelText("foodNutritionLabel.review"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        if showingEditor || showingQueue {
                            food = nil
                            showingQuickAdd = false
                            nutritionLabel = nil
                            showingQueue = false
                            issue = nil
                        } else {
                            dismiss()
                        }
                    } label: {
                        label(showingEditor || showingQueue ? "nutrition.backToSearch" : "nutrition.close")
                    }
                    .disabled(saveTask != nil)
                }
                ToolbarItem(placement: .keyboard) {
                    Button { editingAmount = false } label: { label("nutrition.done") }
                }
            }
        }
        .task(id: account.sessionID) {
            queueEntries = []
            refreshedServerRevision = queue.serverRevision(for: account.session)
            restore()
        }
        .onChange(of: queue.revision(for: account.session)) { _, _ in
            if ready { restore(clearIssue: false) }
        }
        .onChange(of: queue.serverRevision(for: account.session)) { _, _ in refreshDiaryIfNeeded() }
        .interactiveDismissDisabled(saveTask != nil)
        .onDisappear { saveTask?.cancel() }
    }

    private var title: LocalizedStringKey {
        if showingQueue { return "nutrition.queueTitle" }
        if showingQuickAdd { return "nutrition.quickAdd" }
        return food == nil ? "nutrition.logFood" : "nutrition.reviewFood"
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
                    if saveTask != nil {
                        ProgressView { label("nutrition.savingFood") }
                    }
                    Button {
                        issue = nil
                        showingQuickAdd = true
                    } label: {
                        Label { label("nutrition.quickAdd") } icon: { Image(systemName: "square.and.pencil") }
                    }
                    .disabled(saveTask != nil)
                    if !queueEntries.isEmpty {
                        Button {
                            issue = nil
                            showingQueue = true
                        } label: {
                            Label {
                                label("nutrition.queueCount \(queueEntries.count)")
                            } icon: { Image(systemName: "arrow.clockwise") }
                        }
                    }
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
                            .disabled(saveTask != nil)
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

    private var quickAddForm: some View {
        Form {
            Section {
                TextField(text: $quickName) { label("nutrition.quickName") }
                quickNumber("nutrition.energy", text: $quickKcal)
                quickNumber("nutrition.protein", text: $quickProtein)
                quickNumber("nutrition.carbs", text: $quickCarbs)
                quickNumber("nutrition.fat", text: $quickFat)
                mealPicker
            } footer: {
                Text(verbatim: day).monospacedDigit()
            }
            Section {
                Button(action: saveQuick) { label("nutrition.saveFood") }
                if let issue { label(issue).foregroundStyle(.secondary) }
            }
        }
    }

    private func quickNumber(_ key: LocalizedStringKey, text: Binding<String>) -> some View {
        TextField(text: text) { label(key) }
            .keyboardType(.decimalPad)
    }

    private var queueReview: some View {
        Form {
            Section {
                if queue.isSending(for: account.session) {
                    ProgressView { label("nutrition.savingFood") }
                } else if queueEntries.contains(where: { $0.rejection == nil }) {
                    Button { send() } label: { label("nutrition.retrySave") }
                }
                if let issue { label(issue).foregroundStyle(.secondary) }
                if queueEntries.isEmpty { label("nutrition.queueEmpty").foregroundStyle(.secondary) }
            }
            ForEach(queueEntries) { entry in
                Section {
                    let name = language == "bg" ? entry.nameBg : entry.nameEn
                    if let day = entry.copyFromDay {
                        label("nutrition.copyFrom \(day)").font(.headline)
                    } else if let ids = entry.photoEntryIDs {
                        mealPhotoText("mealPhoto.queuedItems \(ids.count)").font(.headline)
                    } else {
                        (name.map { Text(verbatim: $0) } ?? label("nutrition.unnamedFood")).font(.headline)
                    }
                    label(nutritionMealName(entry.meal))
                    if let grams = entry.grams { label("nutrition.grams \(number(grams))") }
                    if let kcal = entry.kcal { label("nutrition.kcal \(number(kcal))") }
                    Text(verbatim: entry.day).monospacedDigit()
                    if entry.rejection == 403 {
                        Button { retryAfterConsent(entry) } label: { label("nutrition.queueRetryConsent") }
                            .disabled(queue.isSending(for: account.session))
                    }
                    Button(role: .destructive) {
                        discardEntry = entry
                        confirmingDiscard = true
                    } label: { label("nutrition.discardPending") }
                        .disabled(queue.isSending(for: account.session))
                } footer: {
                    if let rejection = entry.rejection {
                        label(rejection == 403 ? "nutrition.saveForbidden" : "nutrition.saveInvalid")
                    } else {
                        label("nutrition.pendingFood")
                    }
                }
            }
        }
        .confirmationDialog(label("nutrition.discardConfirm"), isPresented: $confirmingDiscard,
                            titleVisibility: .visible, presenting: discardEntry) { entry in
            Button(role: .destructive) {
                guard ready, let session = account.session else { return }
                do {
                    try queue.discard(entry, for: session)
                    issue = nil
                    onUpdate()
                } catch {
                    issue = "nutrition.pendingStorageError"
                }
            } label: { label("nutrition.discardPending") }
            Button(role: .cancel) {} label: { label("nutrition.close") }
        } message: { _ in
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

    private var parsedAmount: Double? { nutritionDecimal(amount).flatMap { $0 > 0 ? $0 : nil } }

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
        guard ready, saveTask == nil, let session = account.session else { return }
        guard let write = NutritionDiary.FoodLogWrite(day: day, meal: meal, food: food, amount: amount,
                                                      serving: serving) else {
            issue = "nutrition.invalidPortion"
            return
        }
        do {
            let entry = try queue.enqueue(write, nameBg: food.name(in: "bg"), nameEn: food.name(in: "en"), for: session)
            editingAmount = false
            self.food = nil
            send(newEntry: entry.id)
        } catch {
            issue = queueMessage(error)
        }
    }

    private func saveQuick() {
        guard ready, saveTask == nil, let session = account.session else { return }
        guard let kcal = nutritionDecimal(quickKcal), let protein = nutritionDecimal(quickProtein, emptyValue: 0),
              let carbs = nutritionDecimal(quickCarbs, emptyValue: 0), let fat = nutritionDecimal(quickFat, emptyValue: 0) else {
            issue = "nutrition.invalidQuick"
            return
        }
        do {
            let trimmed = quickName.trimmingCharacters(in: .whitespacesAndNewlines)
            let name = trimmed.isEmpty ? quickEntryName() : trimmed
            let entry = try queue.enqueueQuick(day: day, meal: meal, label: name, kcal: kcal,
                                               protein: protein, carbs: carbs, fat: fat, for: session)
            quickName = ""
            quickKcal = ""
            quickProtein = ""
            quickCarbs = ""
            quickFat = ""
            showingQuickAdd = false
            send(newEntry: entry.id)
        } catch {
            issue = queueMessage(error)
        }
    }

    private func saveLabel(name: String, portion: FoodNutritionLabel.Portion) {
        guard ready, saveTask == nil, let session = account.session else { return }
        do {
            let entry = try queue.enqueueQuick(day: day, meal: meal, label: name, kcal: portion.kcal,
                                               protein: portion.protein, carbs: portion.carbs, fat: portion.fat,
                                               allowZeroEnergy: true, for: session)
            nutritionLabel = nil
            send(newEntry: entry.id)
        } catch {
            issue = queueMessage(error)
        }
    }

    private func quickEntryName() -> String {
        if let path = Bundle.main.path(forResource: language, ofType: "lproj"), let bundle = Bundle(path: path) {
            return bundle.localizedString(forKey: "nutrition.quickEntry", value: "Quick entry", table: "Nutrition")
        }
        return Bundle.main.localizedString(forKey: "nutrition.quickEntry", value: "Quick entry", table: "Nutrition")
    }

    private func retryAfterConsent(_ entry: FoodLogQueue.Entry) {
        guard ready, saveTask == nil, let session = account.session else { return }
        do {
            try queue.retryAfterConsent(entry, for: session)
            send()
        } catch {
            issue = queueMessage(error)
        }
    }

    private func send(newEntry: String? = nil) {
        guard ready, saveTask == nil, let session = account.session else { return }
        let sessionID = account.sessionID
        issue = nil
        saveTask = Task {
            defer { saveTask = nil }
            let report = await queue.flush(for: session)
            guard !Task.isCancelled, sessionID == account.sessionID else { return }
            refreshDiaryIfNeeded()
            if report.failure as? ClubError == .http(401) {
                try? account.expire(sessionID)
                return
            }
            if let newEntry {
                switch report.outcomes[newEntry] {
                case .saved:
                    if report.failure == nil { dismiss() }
                    else { issue = "nutrition.saveUnconfirmed" }
                case .erased: issue = "nutrition.erasedFood"
                case .rejected(403): issue = "nutrition.saveForbidden"
                case .rejected: issue = "nutrition.saveInvalid"
                case nil: issue = "nutrition.pendingFood"
                }
            } else if report.outcomes.values.contains(.erased) {
                issue = "nutrition.erasedFood"
            } else if report.failure != nil {
                issue = "nutrition.saveUnconfirmed"
            }
        }
    }

    private func refreshDiaryIfNeeded() {
        guard ready else { return }
        let serverRevision = queue.serverRevision(for: account.session)
        if serverRevision != refreshedServerRevision {
            refreshedServerRevision = serverRevision
            onUpdate()
        }
    }

    private func restore(clearIssue: Bool = true) {
        guard let session = account.session else { return }
        do {
            queueEntries = try queue.entries(for: session)
            if clearIssue { issue = nil }
            loadedOwner = account.sessionID
            if !openedEntry {
                openedEntry = true
                switch entry {
                case .search: break
                case .quickAdd: showingQuickAdd = true
                case .food(let food): choose(food)
                case .nutritionLabel(let reading): nutritionLabel = reading
                }
            }
        } catch {
            loadedOwner = nil
            issue = "nutrition.pendingStorageError"
        }
    }

    private func queueMessage(_ error: Error) -> LocalizedStringKey {
        switch error as? FoodLogQueue.QueueError {
        case .full: "nutrition.queueFull"
        case .invalidQuickEntry: "nutrition.invalidQuick"
        default: "nutrition.pendingStorageError"
        }
    }
}

func nutritionDecimal(_ text: String, emptyValue: Double? = nil) -> Double? {
    let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: ".")
    if cleaned.isEmpty { return emptyValue }
    guard cleaned.allSatisfy({ "0123456789.".contains($0) }),
          let value = Double(cleaned), value.isFinite else { return nil }
    return value
}
