import Foundation

public struct NutritionRecipe: Decodable, Identifiable, Sendable {
    public struct Item: Decodable, Sendable {
        public let foodId: Int
        public let nameBg: String
        public let grams: Double
        public let kcal: Double
    }

    public struct Draft: Encodable, Sendable {
        public struct Ingredient: Encodable, Sendable {
            let foodId: Int?
            let catalogId: String?
            let grams: Double

            public init?(reference: NutritionDiary.Food.Reference, grams: Double) {
                guard grams.isFinite, grams > 0, grams <= 5_000 else { return nil }
                self.grams = grams
                switch reference {
                case .stored(let id):
                    guard id > 0 else { return nil }
                    foodId = id
                    catalogId = nil
                case .catalog(let id):
                    guard !id.isEmpty else { return nil }
                    foodId = nil
                    catalogId = id
                }
            }
        }

        let name: String
        let servingsCount: Int
        let items: [Ingredient]

        public init?(name: String, servingsCount: Int, items: [Ingredient]) {
            let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard (1...100).contains(name.unicodeScalars.count), (1...100).contains(servingsCount),
                  (1...50).contains(items.count), items.reduce(0, { $0 + $1.grams }) <= 50_000 else { return nil }
            self.name = name
            self.servingsCount = servingsCount
            self.items = items
        }
    }

    public let id: Int
    public let ownerId: Int?
    public let clubId: Int?
    public let foodId: Int
    public let name: String
    public let servingsCount: Int
    public let totalGrams: Double
    public let servingGrams: Double
    public let perServing: NutritionDiary.Summary.Totals
    public let per100g: NutritionDiary.Summary.Totals
    public let items: [Item]

    private enum CodingKeys: String, CodingKey {
        case id, ownerId, clubId, foodId, name, servingsCount, totalGrams, servingGrams, perServing, items
        case per100g = "per100G"
    }

    public var food: NutritionDiary.Food { NutritionDiary.Food(recipe: self) }

    public func isOwned(by session: ClubSession) -> Bool {
        session.user.role == "athlete" && ownerId == session.user.id && clubId != nil
    }

    fileprivate func isVisible(to session: ClubSession) -> Bool {
        id > 0 && foodId > 0 && (1...100).contains(servingsCount)
            && (ownerId == nil ? (clubId == nil || clubId == session.user.clubId) : ownerId == session.user.id)
    }
}

public extension ClubAPI {
    func nutritionRecipes(session: ClubSession) async throws -> [NutritionRecipe] {
        guard session.server == server, session.user.role == "athlete" else { throw ClubError.invalidResponse }
        let recipes: [NutritionRecipe] = try await request("/api/recipes", token: session.token)
        guard Set(recipes.map(\.id)).count == recipes.count, recipes.allSatisfy({ $0.isVisible(to: session) }) else {
            throw ClubError.invalidResponse
        }
        return recipes
    }

    func saveNutritionRecipe(_ draft: NutritionRecipe.Draft, editing recipe: NutritionRecipe?,
                             session: ClubSession) async throws -> NutritionRecipe {
        guard session.server == server, session.user.role == "athlete" else { throw ClubError.invalidResponse }
        if let recipe {
            guard recipe.id > 0, recipe.isOwned(by: session), !draft.items.contains(where: { $0.foodId == recipe.foodId })
            else { throw ClubError.invalidResponse }
        }
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        let path = recipe.map { "/api/recipes/\($0.id)" } ?? "/api/recipes"
        let saved: NutritionRecipe = try await request(path, method: recipe == nil ? "POST" : "PUT",
                                                       token: session.token, body: encoder.encode(draft))
        guard saved.isVisible(to: session), saved.isOwned(by: session), saved.name == draft.name,
              saved.servingsCount == draft.servingsCount, recipe.map({ saved.id == $0.id }) ?? true else {
            throw ClubError.invalidResponse
        }
        return saved
    }

    func deleteNutritionRecipe(_ recipe: NutritionRecipe, session: ClubSession) async throws {
        guard session.server == server, recipe.id > 0, recipe.isOwned(by: session) else { throw ClubError.invalidResponse }
        try await requestWithoutResponse("/api/recipes/\(recipe.id)", method: "DELETE", token: session.token)
    }
}
