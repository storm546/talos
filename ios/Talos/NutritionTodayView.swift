import Combine
import SwiftUI
import TalosCore

struct NutritionTodayView: View {
    private struct Request: Equatable {
        let sessionID: UUID
        let day: String
        let revision: Int
    }

    private enum Mutation {
        case delete(NutritionDiary.Entry), complete, reopen

        var title: LocalizedStringKey {
            switch self {
            case .delete: "nutrition.deleteTitle"
            case .complete: "nutrition.completeTitle"
            case .reopen: "nutrition.reopenTitle"
            }
        }

        var button: LocalizedStringKey {
            switch self {
            case .delete: "nutrition.deleteEntry"
            case .complete: "nutrition.completeDay"
            case .reopen: "nutrition.reopenDay"
            }
        }

        var role: ButtonRole? {
            if case .delete = self { return .destructive }
            return nil
        }
    }

    private struct Confirmation {
        let selection: Request
        let date: Date
        let mutation: Mutation
    }

    private struct Notice {
        let sessionID: UUID
        let day: String
        let title: LocalizedStringKey
    }

    private struct MealCopy: Identifiable {
        let selection: Request
        let meal: NutritionDiary.RecentMeal

        var id: NutritionDiary.Meal { meal.id }
    }

    private struct EntryEdit: Identifiable {
        let selection: Request
        let entry: NutritionDiary.Entry

        var id: Int { entry.id }
    }

    @Environment(ClubAccount.self) private var account
    @Environment(\.locale) private var locale
    @Environment(\.scenePhase) private var scenePhase
    @State private var today = Calendar.current.startOfDay(for: .now)
    @State private var selectedDate: Date?
    @State private var revision = 0
    @State private var failed: Request?
    @State private var loaded: (request: Request, diary: NutritionDiary)?
    @State private var recent: (Request, [NutritionDiary.RecentMeal])?
    @State private var mealCopy: MealCopy?
    @State private var editingEntry: EntryEdit?
    @State private var loggingDay: LoggingDay?
    @State private var confirmation: Confirmation?
    @State private var confirming = false
    @State private var mutation: Task<Void, Never>?
    @State private var notice: Notice?

    private struct LoggingDay: Identifiable {
        let id: String
    }

    private struct BarcodeDay: Hashable {
        let day: String
    }

    private struct NutritionLabelDay: Hashable {
        let day: String
    }

    private struct MealReviewDay: Hashable {
        let day: String
        let input: MealReviewView.Input
    }

    private struct NutritionPlanDestination: Hashable {}

    private struct RecipesDay: Hashable {
        let day: String
    }

    private struct CookingDay: Hashable {
        let day: String
    }

    private var date: Date { selectedDate ?? today }

    private var request: Request {
        Request(sessionID: account.sessionID, day: talosDay(date), revision: revision)
    }

    var body: some View {
        let current = request
        List {
            dateControls
            if let notice, notice.sessionID == current.sessionID, notice.day == current.day {
                Section { label(notice.title).foregroundStyle(.secondary) }
            }
            if mutation != nil {
                Section { ProgressView { label("nutrition.updatingDiary") } }
            }

            if let loaded, loaded.request.sessionID == current.sessionID,
               loaded.request.day == current.day, failed != current {
                diaryRows(loaded.diary, selection: loaded.request)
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
        .alert(label(confirmation?.mutation.title ?? "nutrition.deleteTitle"), isPresented: $confirming,
               presenting: confirmation) { action in
            Button(role: action.mutation.role) {
                perform(action)
            } label: { label(action.mutation.button) }
            Button(role: .cancel) { confirmation = nil } label: { label("nutrition.cancel") }
        } message: { action in
            mutationMessage(action)
        }
        .onChange(of: current) { _, _ in
            confirming = false
            confirmation = nil
            mealCopy = nil
            editingEntry = nil
        }
        .onDisappear { mutation?.cancel() }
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
            .scrollDismissesKeyboard(.immediately)
        }
        .sheet(item: $mealCopy) { preview in
            RepeatMealReview(meal: preview.meal, destination: preview.selection.day) {
                try enqueueCopy(preview)
            }
        }
        .sheet(item: $editingEntry) { edit in
            NutritionEntryEditor(entry: edit.entry, owner: edit.selection.sessionID) {
                loaded = nil
                revision += 1
                show("nutrition.entryUpdated", for: edit.selection)
            }
        }
        .navigationDestination(for: BarcodeDay.self) { selected in
            FoodBarcodeView(day: selected.day) {
                loaded = nil
                revision += 1
            }
        }
        .navigationDestination(for: NutritionLabelDay.self) { selected in
            FoodNutritionLabelView(day: selected.day) {
                loaded = nil
                revision += 1
            }
        }
        .navigationDestination(for: MealReviewDay.self) { selected in
            MealReviewView(day: selected.day, input: selected.input) {
                loaded = nil
                revision += 1
            }
        }
        .navigationDestination(for: NutritionPlanDestination.self) { _ in
            NutritionPlanView {
                loaded = nil
                revision += 1
            }
        }
        .navigationDestination(for: RecipesDay.self) { selected in
            NutritionRecipesView(day: selected.day) {
                loaded = nil
                revision += 1
            }
        }
        .navigationDestination(for: CookingDay.self) { selected in CookingView(day: selected.day) }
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
            NavigationLink(value: BarcodeDay(day: request.day)) {
                Label { barcodeText("foodBarcode.title") } icon: { Image(systemName: "barcode.viewfinder") }
            }
            NavigationLink(value: NutritionLabelDay(day: request.day)) {
                Label { nutritionLabelText("foodNutritionLabel.title") } icon: { Image(systemName: "text.viewfinder") }
            }
            NavigationLink(value: MealReviewDay(day: request.day, input: .photo)) {
                Label { mealPhotoText("mealPhoto.title") } icon: { Image(systemName: "camera") }
            }
            NavigationLink(value: MealReviewDay(day: request.day, input: .text)) {
                Label { mealPhotoText("mealPhoto.textTitle") } icon: { Image(systemName: "text.alignleft") }
            }
            NavigationLink(value: RecipesDay(day: request.day)) {
                Label { recipeText("recipe.title") } icon: { Image(systemName: "book") }
            }
            NavigationLink(value: CookingDay(day: request.day)) {
                Label { cookingText("cook.title") } icon: { Image(systemName: "fork.knife") }
            }
            NavigationLink(value: NutritionPlanDestination()) {
                Label { nutritionPlanText("nutritionPlan.title") } icon: { Image(systemName: "target") }
            }
            .accessibilityIdentifier("nutrition-plan-link")
            AssistantLink(prompt: "assistant.foodDraft \(date.formatted(.dateTime.day().month(.wide).year().locale(locale)))")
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
    private func diaryRows(_ diary: NutritionDiary, selection: Request) -> some View {
        let meals = recent?.0 == selection ? recent?.1 ?? [] : []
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
            if let newest = meals.first { repeatButton(newest, selection: selection) }
        } header: {
            label("nutrition.loggedTotals")
        }
        if let target = diary.summary.target {
            Section {
                NutritionTargetRows(target: target)
            } header: {
                nutritionPlanText("nutritionPlan.targets")
            }
        }

        ForEach(NutritionDiary.Meal.allCases) { meal in
            let entries = diary.meals[meal, default: []]
            Section {
                if entries.isEmpty {
                    label("nutrition.emptyMeal").foregroundStyle(.secondary)
                } else {
                    ForEach(entries) { entry in
                        entryRow(entry, selection: selection)
                    }
                }
                if let source = meals.dropFirst().first(where: { $0.meal == meal }) {
                    repeatButton(source, selection: selection)
                }
            } header: {
                mealHeading(meal, kcal: entries.isEmpty ? nil : diary.summary.byMealKcal[meal.rawValue])
            }
        }
        Section {
            Button {
                confirm(.complete, selection: selection)
            } label: { label("nutrition.completeDay") }
            Button {
                confirm(.reopen, selection: selection)
            } label: { label("nutrition.reopenDay") }
        } header: {
            label("nutrition.dayCompletion")
        } footer: {
            label("nutrition.completeNote")
        }
        .disabled(mutation != nil || selection != request)
    }

    private func repeatButton(_ meal: NutritionDiary.RecentMeal, selection: Request) -> some View {
        Button { mealCopy = MealCopy(selection: selection, meal: meal) } label: {
            label("nutrition.repeatMeal \(label(nutritionMealName(meal.meal)))")
        }
        .accessibilityIdentifier("nutrition-repeat-\(meal.meal.rawValue)")
        .disabled(mutation != nil || selection != request)
    }

    private func enqueueCopy(_ preview: MealCopy) throws {
        let selection = preview.selection
        guard selection == request, mutation == nil, let session = account.session else { throw CancellationError() }
        let queue = PendingFoodLogs.queue
        let entry = try queue.enqueueCopy(preview.meal, to: selection.day, for: session)
        mealCopy = nil
        mutation = Task {
            defer { mutation = nil }
            let report = await queue.flush(for: session)
            guard !Task.isCancelled, account.sessionID == selection.sessionID else { return }
            if report.failure as? ClubError == .http(401) { try? account.expire(selection.sessionID); return }
            switch report.outcomes[entry.id] {
            case .saved: show("nutrition.mealCopied", for: selection)
            case .erased: show("nutrition.copyErased", for: selection)
            case .rejected(403): show("nutrition.saveForbidden", for: selection)
            case .rejected: show("nutrition.copyRejected", for: selection)
            case nil: show("nutrition.copyQueued", for: selection)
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

    private func entryRow(_ entry: NutritionDiary.Entry, selection: Request) -> some View {
        let name = foodName(entry)
        return HStack {
            LabeledContent {
                calories(entry.kcal).monospacedDigit()
            } label: {
                VStack(alignment: .leading, spacing: 4) {
                    name
                    if let amount = entry.grams {
                        grams(amount).foregroundStyle(.secondary)
                    } else if entry.name(in: language) != nil {
                        label("nutrition.quickEntry").foregroundStyle(.secondary)
                    }
                }
            }
            .accessibilityElement(children: .combine)

            Button {
                editingEntry = EntryEdit(selection: selection, entry: entry)
            } label: {
                Image(systemName: "pencil")
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(label("nutrition.editNamed \(name)"))
            .accessibilityIdentifier("nutrition-edit-\(entry.id)")
            .disabled(mutation != nil || selection != request)
            Button {
                confirm(.delete(entry), selection: selection)
            } label: {
                Image(systemName: "trash")
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .foregroundStyle(.red)
            .accessibilityLabel(label("nutrition.deleteNamed \(name)"))
            .accessibilityIdentifier("nutrition-delete-\(entry.id)")
            .disabled(mutation != nil || selection != request)
        }
    }

    private var language: String { locale.language.languageCode?.identifier ?? "en" }

    private func foodName(_ entry: NutritionDiary.Entry) -> Text {
        entry.name(in: language).map { Text(verbatim: $0) } ?? label("nutrition.quickEntry")
    }

    private func confirm(_ action: Mutation, selection: Request) {
        guard selection == request, mutation == nil else { return }
        confirmation = Confirmation(selection: selection, date: date, mutation: action)
        confirming = true
    }

    private func mutationMessage(_ action: Confirmation) -> Text {
        let dateText = action.date.formatted(.dateTime.day().month(.wide).year().locale(locale))
        switch action.mutation {
        case .delete(let entry):
            let amount = entry.grams.map(grams) ?? calories(entry.kcal)
            let meal = label(nutritionMealName(entry.meal))
            return label("nutrition.deleteDescription \(foodName(entry)) \(amount) \(meal) \(dateText)")
        case .complete:
            return label("nutrition.completeDescription \(dateText)")
        case .reopen:
            return label("nutrition.reopenDescription \(dateText)")
        }
    }

    private func perform(_ action: Confirmation) {
        confirmation = nil
        let selection = action.selection
        guard mutation == nil, selection == request, let session = account.session,
              session.user.role == "athlete" else { return }
        notice = nil

        switch action.mutation {
        case .delete(let entry):
            guard loaded?.request == selection,
                  loaded?.diary.meals[entry.meal]?.contains(where: { $0.id == entry.id }) == true else { return }
        case .complete, .reopen:
            break
        }

        mutation = Task {
            defer { mutation = nil }
            guard !Task.isCancelled, request == selection else { return }
            let api = ClubAPI(server: session.server)
            let title: LocalizedStringKey
            do {
                let queue = PendingFoodLogs.queue
                switch action.mutation {
                case .delete(let entry):
                    // If the server accepted a queued entry but its response was lost, retire the
                    // same local retry so an older server cannot recreate the entry after deletion.
                    if let id = entry.submissionID,
                       let retry = try queue.entries(for: session).first(where: { $0.id == id }) {
                        guard !queue.isSending(for: session) else {
                            show("nutrition.deleteSyncing", for: selection)
                            return
                        }
                        try queue.discard(retry, for: session)
                    }
                    try await api.deleteNutritionEntry(entry, day: selection.day, session: session)
                    title = "nutrition.deleted"
                case .complete:
                    if try queue.entries(for: session).contains(where: { $0.day == selection.day }) {
                        show("nutrition.completeQueued", for: selection)
                        return
                    }
                    try await api.completeNutritionDay(selection.day, session: session)
                    title = "nutrition.completed"
                case .reopen:
                    try await api.reopenNutritionDay(selection.day, session: session)
                    title = "nutrition.reopened"
                }
            } catch {
                if error as? ClubError == .http(401) {
                    try? account.expire(selection.sessionID)
                    return
                }
                if error as? ClubError == .http(404) {
                    switch action.mutation {
                    case .delete: title = "nutrition.deleteMissing"
                    case .reopen: title = "nutrition.reopenMissing"
                    case .complete:
                        show("nutrition.completionUnavailable", for: selection)
                        return
                    }
                } else {
                    if !Task.isCancelled {
                        show(failureTitle(action.mutation, error: error as? ClubError), for: selection)
                    }
                    return
                }
            }

            TodayOfflineCache.snapshot.invalidate(for: session)
            guard !Task.isCancelled, account.sessionID == selection.sessionID else { return }
            if request.day == selection.day {
                loaded = nil
                revision += 1
                show(title, for: selection)
            }
        }
    }

    private func show(_ title: LocalizedStringKey, for selection: Request) {
        guard account.sessionID == selection.sessionID, request.day == selection.day else { return }
        notice = Notice(sessionID: selection.sessionID, day: selection.day, title: title)
    }

    private func failureTitle(_ mutation: Mutation, error: ClubError?) -> LocalizedStringKey {
        if error == .http(403) { return "nutrition.editForbidden" }
        switch mutation {
        case .delete: return "nutrition.deleteFailed"
        case .complete: return error == .http(422) ? "nutrition.invalidCompleteDay" : "nutrition.completionFailed"
        case .reopen: return "nutrition.completionFailed"
        }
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
        let api = ClubAPI(server: session.server)
        async let repeats = try? api.recentNutritionMeals(before: selected.day, session: session)
        do {
            let diary = try await api.nutritionDiary(day: selected.day, session: session)
            guard !Task.isCancelled, request == selected else { return }
            loaded = (selected, diary)
            failed = nil
            let meals = await repeats ?? []
            guard !Task.isCancelled, request == selected else { return }
            recent = (selected, meals)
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
