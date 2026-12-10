import PhotosUI
import SwiftUI
import TalosCore
import UIKit

@MainActor
struct MealReviewView: View {
    enum Input: Hashable { case photo, text }

    let day: String
    var input: Input = .photo
    var didSave: () -> Void = {}

    @Environment(ClubAccount.self) private var account
    @Environment(\.locale) private var locale
    @Environment(\.scenePhase) private var scenePhase
    @State private var draft: ReviewedMeal?
    @State private var selected: PhotosPickerItem?
    @State private var photo: Data?
    @State private var mealDescription = ""
    @State private var owner: UUID?
    @State private var meal: NutritionDiary.Meal = .breakfast
    @State private var camera = false
    @State private var manual = false
    @State private var work: Task<Void, Never>?
    @State private var status: LocalizedStringKey?
    @State private var confirmDiscard = false

    private var language: String { locale.language.languageCode?.identifier ?? "en" }
    private var ready: Bool { owner == account.sessionID && account.session?.user.role == "athlete" }
    private var validDescription: Bool {
        (1...500).contains(mealDescription.trimmingCharacters(in: .whitespacesAndNewlines).unicodeScalars.count)
    }

    var body: some View {
        Form {
            if ready {
                if let status { mealPhotoText(status).foregroundStyle(.secondary) }
                if work != nil {
                    ProgressView { mealPhotoText("mealPhoto.working") }
                } else if let review = Binding($draft) {
                    photoReview(review)
                } else {
                    inputControls
                }
            }
        }
        .navigationTitle(mealPhotoText(input == .photo ? "mealPhoto.title" : "mealPhoto.textTitle"))
        .navigationBarTitleDisplayMode(.inline)
        .privacySensitive()
        .task(id: account.sessionID) { restore() }
        .onChange(of: draft) { _, value in if let value { persist(value) } }
        .onChange(of: selected) { _, item in
            if let item { prepare { try await item.loadTransferable(type: LocalPhoto.self)?.data } }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { work?.cancel(); photo = nil; selected = nil }
        }
        .onDisappear {
            if !camera && !manual { work?.cancel() }
        }
        .fullScreenCover(isPresented: $camera) {
            DevicePhotoCamera(title: mealPhotoText("mealPhoto.camera"),
                              unavailable: mealPhotoText("mealPhoto.cameraUnavailable"),
                              denied: mealPhotoText("mealPhoto.cameraDenied"),
                              restricted: mealPhotoText("mealPhoto.cameraDenied"),
                              settings: nutritionLabelText("foodNutritionLabel.settings")) { bytes in
                camera = false
                prepare { bytes }
            }
        }
        .sheet(isPresented: $manual) { FoodLogView(day: day, entry: .quickAdd, onUpdate: didSave) }
        .alert(mealPhotoText("mealPhoto.discardTitle"), isPresented: $confirmDiscard) {
            Button(role: .destructive, action: discard) { mealPhotoText("mealPhoto.discard") }
            Button("common.cancel", role: .cancel) {}
        }
    }

    private var inputControls: some View {
        Section {
            Picker(selection: $meal) {
                ForEach(NutritionDiary.Meal.allCases) { slot in Text(nutritionMealName(slot), tableName: "Nutrition").tag(slot) }
            } label: { Text("nutrition.meal", tableName: "Nutrition") }
            if input == .photo {
                if let photo, let image = UIImage(data: photo) {
                    Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 240)
                        .accessibilityLabel(mealPhotoText("mealPhoto.preview"))
                    Button(action: analyse) { mealPhotoText("mealPhoto.analyse") }
                }
                Button { camera = true } label: { mealPhotoText("mealPhoto.camera") }
                PhotosPicker(selection: $selected, matching: .images, preferredItemEncoding: .current) {
                    mealPhotoText("mealPhoto.library")
                }
            } else {
                TextField(text: $mealDescription, axis: .vertical) { mealPhotoText("mealPhoto.textPlaceholder") }
                    .lineLimit(3...6)
                    .accessibilityIdentifier("meal-description")
                Button(action: analyse) { mealPhotoText("mealPhoto.textAnalyse") }
                    .disabled(!validDescription)
                    .accessibilityIdentifier("meal-description-submit")
            }
            Button { manual = true } label: { mealPhotoText("mealPhoto.manual") }
        } footer: { mealPhotoText(input == .photo ? "mealPhoto.privacy" : "mealPhoto.textPrivacy") }
    }

    @ViewBuilder private func photoReview(_ review: Binding<ReviewedMeal>) -> some View {
        Section {
            Picker(selection: review.meal) {
                ForEach(NutritionDiary.Meal.allCases) { slot in Text(nutritionMealName(slot), tableName: "Nutrition").tag(slot) }
            } label: { Text("nutrition.meal", tableName: "Nutrition") }
        } footer: { mealPhotoText("mealPhoto.estimateNote") }

        ForEach(review.rows) { row in
            Section {
                Toggle(isOn: row.picked) { Text(verbatim: row.wrappedValue.name) }
                number("mealPhoto.grams", value: row.grams)
                if let amount = nutritionDecimal(row.wrappedValue.grams),
                   let per100 = nutritionDecimal(row.wrappedValue.kcalPer100), (0.1...5_000).contains(amount) {
                    let total = (per100 * amount / 100).formatted(.number.precision(.fractionLength(0...1)).locale(locale))
                    Text("nutrition.kcal \(total)", tableName: "Nutrition").foregroundStyle(.secondary)
                }
                if !row.wrappedValue.matchesFood {
                    TextField(text: row.name) { Text("nutrition.quickName", tableName: "Nutrition") }
                    number("mealPhoto.kcal", value: row.kcalPer100)
                    number("mealPhoto.protein", value: row.proteinPer100)
                    number("mealPhoto.carbs", value: row.carbsPer100)
                    number("mealPhoto.fat", value: row.fatPer100)
                }
                NavigationLink {
                    NutritionFoodPicker(term: row.wrappedValue.name, meal: review.wrappedValue.meal,
                                        title: mealPhotoText("mealPhoto.replace")) { food in
                        var updated = row.wrappedValue
                        updated.replace(with: food, language: language)
                        row.wrappedValue = updated
                    }
                } label: { mealPhotoText("mealPhoto.replace") }
            } footer: {
                if let source = row.wrappedValue.source {
                    mealPhotoText(LocalizedStringKey("mealPhoto.source." + source.rawValue))
                }
                if (row.wrappedValue.confidence ?? 1) < 0.5 { mealPhotoText("mealPhoto.uncertain") }
            }
        }

        Section {
            Button(action: save) { mealPhotoText("mealPhoto.save") }
                .disabled(!review.wrappedValue.rows.contains(where: \.picked))
            Button(role: .destructive) { confirmDiscard = true } label: { mealPhotoText("mealPhoto.discard") }
        }
    }

    private func number(_ title: LocalizedStringKey, value: Binding<String>) -> some View {
        TextField(text: value) { mealPhotoText(title) }.keyboardType(.decimalPad)
    }

    private func prepare(_ load: @escaping @MainActor () async throws -> Data?) {
        guard ready, work == nil else { return }
        let current = account.sessionID
        status = nil
        photo = nil
        work = Task {
            defer { work = nil; selected = nil }
            do {
                guard let bytes = try await load() else { throw LocalPhoto.Failure.unreadable }
                try Task.checkCancellation()
                let worker = Task.detached(priority: .userInitiated) { try LocalPhoto.jpegForMealPhoto(bytes) }
                let result = try await withTaskCancellationHandler { try await worker.value } onCancel: { worker.cancel() }
                guard current == account.sessionID, !Task.isCancelled, scenePhase != .background else { return }
                photo = result
            } catch {
                if current == account.sessionID, !Task.isCancelled { status = "mealPhoto.unreadable" }
            }
        }
    }

    private func analyse() {
        guard ready, work == nil, let session = account.session,
              input == .photo ? photo != nil : validDescription else { return }
        let current = account.sessionID
        let slot = meal
        let photo = photo
        let description = mealDescription
        status = nil
        work = Task {
            defer { work = nil }
            do {
                let api = ClubAPI(server: session.server)
                let review: ReviewedMeal
                if input == .photo, let photo {
                    let items = try await api.analyseMealPhoto(photo, meal: slot, session: session)
                    review = ReviewedMeal(day: day, meal: slot, suggestions: items, language: language)
                } else {
                    review = try await api.analyseMealText(description, day: day, meal: slot, language: language, session: session)
                }
                guard current == account.sessionID, !Task.isCancelled, scenePhase != .background else { return }
                guard !review.rows.isEmpty else {
                    status = input == .photo ? "mealPhoto.empty" : "mealPhoto.textEmpty"
                    return
                }
                draft = review
                self.photo = nil
                mealDescription = ""
            } catch {
                guard current == account.sessionID, !Task.isCancelled else { return }
                switch error as? ClubError {
                case .http(401): try? account.expire(current)
                case .http(403): status = "mealPhoto.forbidden"
                case .http(429): status = "mealPhoto.rateLimited"
                default: status = "mealPhoto.unavailable"
                }
            }
        }
    }

    private func save() {
        guard ready, work == nil, let draft, let session = account.session else { return }
        let queue = PendingFoodLogs.queue
        let current = account.sessionID
        let entry: FoodLogQueue.Entry
        do {
            entry = try queue.enqueueMealReview(draft, for: session)
        } catch {
            status = error as? ClubError == .invalidResponse ? "mealPhoto.invalid" : "mealPhoto.storage"
            return
        }
        self.draft = nil
        do { try removeDraft(session: session) } catch { status = "mealPhoto.storage" }
        work = Task {
            defer { work = nil }
            let report = await queue.flush(for: session)
            guard !Task.isCancelled, account.sessionID == current else { return }
            if report.failure as? ClubError == .http(401) { try? account.expire(current); return }
            switch report.outcomes[entry.id] {
            case .saved: status = "mealPhoto.saved"; didSave()
            case .erased: status = "mealPhoto.erased"; didSave()
            case .rejected(403): status = "mealPhoto.consent"
            case .rejected: status = "mealPhoto.rejected"
            case nil: status = "mealPhoto.queued"
            }
        }
    }

    private func draftURL(session: ClubSession) throws -> URL {
        let folder = input == .photo ? "MealPhotoReviews" : "MealTextReviews"
        return try StrengthWorkoutStore.protectedFile(in: folder, owner: session.owner + "\n" + day)
    }

    private func restore() {
        work?.cancel()
        draft = nil
        photo = nil
        mealDescription = ""
        status = nil
        meal = NutritionDiary.Meal.suggested(for: day)
        owner = account.sessionID
        guard ready, let session = account.session else { return }
        do {
            let restored = try JSONDecoder().decode(ReviewedMeal.self, from: Data(contentsOf: draftURL(session: session)))
            if restored.day == day { draft = restored }
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
        } catch { status = "mealPhoto.storage" }
    }

    private func persist(_ value: ReviewedMeal) {
        guard ready, value.day == day, let session = account.session else { return }
        do { try JSONEncoder().encode(value).write(to: draftURL(session: session), options: [.atomic, .completeFileProtection]) }
        catch { status = "mealPhoto.storage" }
    }

    private func discard() {
        guard ready, let session = account.session else { return }
        do {
            try removeDraft(session: session)
            draft = nil
            status = nil
        } catch { status = "mealPhoto.storage" }
    }

    private func removeDraft(session: ClubSession) throws {
        do { try FileManager.default.removeItem(at: draftURL(session: session)) }
        catch let error as CocoaError where error.code == .fileNoSuchFile { }
    }
}

@MainActor
struct NutritionFoodPicker: View {
    let meal: NutritionDiary.Meal
    let title: Text
    let excludedFoodID: Int?
    let choose: (NutritionDiary.Food) -> Void
    @Environment(ClubAccount.self) private var account
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @State private var term: String
    @State private var rows: [NutritionDiary.Food] = []
    @State private var failed = false

    init(term: String = "", meal: NutritionDiary.Meal, title: Text, excludedFoodID: Int? = nil,
         choose: @escaping (NutritionDiary.Food) -> Void) {
        self.meal = meal
        self.title = title
        self.excludedFoodID = excludedFoodID
        self.choose = choose
        _term = State(initialValue: term)
    }

    var body: some View {
        List {
            if failed { mealPhotoText("mealPhoto.searchFailed") }
            ForEach(rows) { food in
                if let name = food.name(in: locale.language.languageCode?.identifier ?? "en"), food.id != nil {
                    Button(name) { choose(food); dismiss() }
                }
            }
        }
        .navigationTitle(title)
        .searchable(text: $term)
        .task(id: term) {
            let query = term.trimmingCharacters(in: .whitespacesAndNewlines)
            rows = []
            failed = false
            guard query.count >= 2, let session = account.session else { return }
            let current = account.sessionID
            do {
                try await Task.sleep(for: .milliseconds(300))
                let result = try await ClubAPI(server: session.server).foods(query: query, meal: meal, offset: 0, session: session)
                if !Task.isCancelled, current == account.sessionID {
                    rows = result.filter { food in
                        guard let excludedFoodID else { return true }
                        return food.id != .stored(excludedFoodID)
                    }
                }
            } catch {
                guard !Task.isCancelled, current == account.sessionID else { return }
                if error as? ClubError == .http(401) { try? account.expire(current) }
                else { failed = true }
            }
        }
    }
}

func mealPhotoText(_ key: LocalizedStringKey) -> Text { Text(key, tableName: "MealPhoto") }
