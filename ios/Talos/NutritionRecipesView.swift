import SwiftUI
import TalosCore

@MainActor
struct NutritionRecipesView: View {
    private enum Sheet: Identifiable {
        case add, edit(NutritionRecipe), log(NutritionRecipe)

        var id: String {
            switch self {
            case .add: "add"
            case .edit(let recipe): "edit-\(recipe.id)"
            case .log(let recipe): "log-\(recipe.id)"
            }
        }
    }

    private struct Request: Equatable {
        let sessionID: UUID
        let revision: Int
    }

    let day: String
    var didLog: () -> Void = {}

    @Environment(ClubAccount.self) private var account
    @Environment(\.locale) private var locale
    @State private var response: (Request, [NutritionRecipe])?
    @State private var failure: Request?
    @State private var revision = 0
    @State private var sheet: Sheet?

    private var request: Request { Request(sessionID: account.sessionID, revision: revision) }

    var body: some View {
        let current = request
        List {
            if let (loaded, recipes) = response, loaded == current, let session = account.session {
                if recipes.isEmpty {
                    recipeText("recipe.empty").foregroundStyle(.secondary)
                }
                ForEach(recipes) { recipe in
                    Section {
                        LabeledContent {
                            Text("nutrition.kcal \(recipe.perServing.kcal.formatted(.number.precision(.fractionLength(0...1)).locale(locale)))", tableName: "Nutrition")
                        } label: { recipeText("recipe.perServing") }
                        recipeText("recipe.portions \(recipe.servingsCount)")
                            .foregroundStyle(.secondary)
                        Button { sheet = .log(recipe) } label: { recipeText("recipe.log") }
                        if recipe.isOwned(by: session) {
                            Button { sheet = .edit(recipe) } label: { recipeText("recipe.edit") }
                        }
                    } header: {
                        Text(verbatim: recipe.name)
                    }
                }
            } else if failure == current {
                recipeText("recipe.loadFailed").foregroundStyle(.secondary)
                Button { revision += 1 } label: { Text("common.retry") }
            } else {
                ProgressView()
            }
        }
        .navigationTitle(recipeText("recipe.title"))
        .privacySensitive()
        .task(id: current) { await load(current) }
        .refreshable { revision += 1 }
        .onChange(of: account.sessionID) { _, _ in sheet = nil }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { sheet = .add } label: { recipeText("recipe.new") }
            }
        }
        .sheet(item: $sheet) { selected in
            switch selected {
            case .add: recipeEditor(nil, owner: current.sessionID)
            case .edit(let recipe): recipeEditor(recipe, owner: current.sessionID)
            case .log(let recipe): FoodLogView(day: day, entry: .food(recipe.food), onUpdate: didLog)
            }
        }
    }

    private func recipeEditor(_ recipe: NutritionRecipe?, owner: UUID) -> some View {
        NavigationStack {
            NutritionRecipeEditor(day: day, recipe: recipe, owner: owner) {
                guard owner == account.sessionID else { return }
                revision += 1
            }
        }
    }

    private func load(_ selected: Request) async {
        guard let session = account.session, session.user.role == "athlete" else { return }
        do {
            let recipes = try await ClubAPI(server: session.server).nutritionRecipes(session: session)
            guard !Task.isCancelled, request == selected else { return }
            failure = nil
            response = (selected, recipes)
        } catch {
            guard !Task.isCancelled, request == selected else { return }
            if error as? ClubError == .http(401) { try? account.expire(selected.sessionID) }
            else {
                response = nil
                failure = selected
            }
        }
    }
}

@MainActor
private struct NutritionRecipeEditor: View {
    private struct Line: Identifiable {
        let id = UUID()
        let reference: NutritionDiary.Food.Reference
        let name: String
        let kcalPerGram: Double
        var grams: String

        var ingredient: NutritionRecipe.Draft.Ingredient? {
            nutritionDecimal(grams).flatMap { NutritionRecipe.Draft.Ingredient(reference: reference, grams: $0) }
        }
    }

    let day: String
    let recipe: NutritionRecipe?
    let owner: UUID
    let didUpdate: () -> Void

    @Environment(ClubAccount.self) private var account
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @State private var name: String
    @State private var portions: String
    @State private var ingredients: [Line]
    @State private var work: Task<Void, Never>?
    @State private var issue: LocalizedStringKey?
    @State private var confirmDelete = false

    init(day: String, recipe: NutritionRecipe?, owner: UUID, didUpdate: @escaping () -> Void) {
        self.day = day
        self.recipe = recipe
        self.owner = owner
        self.didUpdate = didUpdate
        _name = State(initialValue: recipe?.name ?? "")
        _portions = State(initialValue: String(recipe?.servingsCount ?? 1))
        _ingredients = State(initialValue: recipe?.items.map { item in
            Line(reference: .stored(item.foodId), name: item.nameBg, kcalPerGram: item.kcal / item.grams,
                 grams: String(item.grams))
        } ?? [])
    }

    var body: some View {
        Form {
            Section {
                TextField(text: $name) { recipeText("recipe.name") }
                TextField(text: $portions) { recipeText("recipe.servingCount") }.keyboardType(.numberPad)
                if let servings = Int(portions), (1...100).contains(servings), !ingredients.isEmpty {
                    let kcal = ingredients.reduce(0.0) { total, item in
                        total + (nutritionDecimal(item.grams) ?? 0) * item.kcalPerGram
                    } / Double(servings)
                    LabeledContent {
                        Text("nutrition.kcal \(kcal.formatted(.number.precision(.fractionLength(0...1)).locale(locale)))", tableName: "Nutrition")
                    } label: { recipeText("recipe.perServing") }
                }
            }
            Section {
                ForEach($ingredients) { line in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(verbatim: line.wrappedValue.name)
                        TextField(text: line.grams) { recipeText("recipe.amount") }.keyboardType(.decimalPad)
                    }
                }
                .onDelete { ingredients.remove(atOffsets: $0) }
                NavigationLink {
                    NutritionFoodPicker(meal: NutritionDiary.Meal.suggested(for: day),
                                        title: recipeText("recipe.addIngredient"), excludedFoodID: recipe?.foodId) { food in
                        guard account.sessionID == owner, ingredients.count < 50, let id = food.id,
                              let name = food.name(in: locale.language.languageCode?.identifier ?? "en") else { return }
                        ingredients.append(Line(reference: id, name: name, kcalPerGram: food.kcal / 100, grams: "100"))
                    }
                } label: { recipeText("recipe.addIngredient") }
                    .disabled(ingredients.count >= 50)
            } header: { recipeText("recipe.ingredients") }
            if let issue { recipeText(issue).foregroundStyle(.secondary) }
            if work != nil { ProgressView() }
            if recipe != nil {
                Button(role: .destructive) { confirmDelete = true } label: { recipeText("recipe.delete") }
            }
        }
        .navigationTitle(recipeText(recipe == nil ? "recipe.new" : "recipe.edit"))
        .navigationBarTitleDisplayMode(.inline)
        .privacySensitive()
        .interactiveDismissDisabled(work != nil)
        .disabled(work != nil)
        .onDisappear { work?.cancel() }
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("common.cancel") { dismiss() }.disabled(work != nil)
            }
            ToolbarItem(placement: .confirmationAction) {
                Button(action: save) { recipeText("recipe.save") }.disabled(work != nil)
            }
        }
        .alert(recipeText("recipe.deleteQuestion"), isPresented: $confirmDelete) {
            if let recipe {
                Button(role: .destructive) {
                    update(error: "recipe.deleteFailed") { api, session in
                        do { try await api.deleteNutritionRecipe(recipe, session: session) }
                        catch ClubError.http(404) { }
                    }
                } label: { recipeText("recipe.delete") }
            }
            Button("common.cancel", role: .cancel) {}
        }
    }

    private func save() {
        let items = ingredients.compactMap(\.ingredient)
        guard items.count == ingredients.count, let count = Int(portions),
              let draft = NutritionRecipe.Draft(name: name, servingsCount: count, items: items) else {
            issue = "recipe.invalid"
            return
        }
        update(error: "recipe.saveFailed") { api, session in
            _ = try await api.saveNutritionRecipe(draft, editing: recipe, session: session)
        }
    }

    private func update(error message: LocalizedStringKey, perform: @escaping (ClubAPI, ClubSession) async throws -> Void) {
        guard work == nil, owner == account.sessionID, let session = account.session else { return }
        issue = nil
        work = Task {
            defer { work = nil }
            do {
                try await perform(ClubAPI(server: session.server), session)
                guard !Task.isCancelled, account.sessionID == owner else { return }
                didUpdate()
                dismiss()
            } catch {
                guard !Task.isCancelled, account.sessionID == owner else { return }
                if error as? ClubError == .http(401) { try? account.expire(owner) }
                else { issue = message }
            }
        }
    }
}

func recipeText(_ key: LocalizedStringKey) -> Text { Text(key, tableName: "NutritionRecipes") }
