import Foundation

public struct PantryCooking {
    public enum Goal: String, CaseIterable, Identifiable, Encodable, Sendable {
        case highProtein = "high_protein"
        case light, any

        public var id: String { rawValue }
    }

    public struct PantryItem: Decodable, Sendable {
        public let label: String
        public let labelBg: String?

        public func name(language: String) -> String { language == "bg" ? labelBg ?? label : label }
    }

    public struct Store: Decodable, Sendable {
        public let name: String
        public let brand: String
        public let distanceM: Double
    }

    public struct NearbyStores: Decodable, Sendable {
        public let stores: [Store]
        public let attribution: String
    }

    struct Location: Encodable, Equatable, Sendable {
        let lat: Double
        let lon: Double

        init?(latitude: Double, longitude: Double) {
            guard (-90...90).contains(latitude), (-180...180).contains(longitude) else { return nil }
            lat = (latitude * 100).rounded() / 100
            lon = (longitude * 100).rounded() / 100
        }
    }

    public struct Idea: Decodable, Sendable {
        public struct Ingredient: Decodable, Sendable {
            public let label: String
            public let grams: Double
            public let fromPantry: Bool
            let foodId: Int?
            let catalogId: String?

            var draftIngredient: NutritionRecipe.Draft.Ingredient? {
                if let foodId {
                    return NutritionRecipe.Draft.Ingredient(reference: .stored(foodId), grams: grams)
                }
                if let catalogId {
                    return NutritionRecipe.Draft.Ingredient(reference: .catalog(catalogId), grams: grams)
                }
                return nil
            }
        }

        public let name: String
        public let minutes: Int?
        public let servings: Int
        public let ingredients: [Ingredient]
        public let steps: [String]
        public let missing: [String]
        public let perServing: NutritionDiary.Summary.Totals
        public let nutritionComplete: Bool
        public let storesLine: String?

        public var recipeDraft: NutritionRecipe.Draft? {
            NutritionRecipe.Draft(name: name, servingsCount: servings, items: ingredients.compactMap(\.draftIngredient))
        }
    }
}

public extension ClubAPI {
    func analysePantryPhoto(_ jpeg: Data, session: ClubSession) async throws -> [PantryCooking.PantryItem] {
        struct Photo: Encodable { let imageJpegBase64: String }
        struct Response: Decodable { let ingredients: [PantryCooking.PantryItem] }

        guard session.server == server, session.user.role == "athlete",
              !jpeg.isEmpty, jpeg.count <= 2 * 1_024 * 1_024 else { throw ClubError.invalidResponse }
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        let body = try encoder.encode(Photo(imageJpegBase64: jpeg.base64EncodedString()))
        let parsed: Response = try await request("/api/me/nutrition/pantry", method: "POST", token: session.token, body: body)
        guard parsed.ingredients.count <= 30 else { throw ClubError.invalidResponse }
        return parsed.ingredients
    }

    func cookingIdeas(ingredients: [String], goal: PantryCooking.Goal, language: String, stores: [PantryCooking.Store],
                      session: ClubSession) async throws -> [PantryCooking.Idea] {
        struct NearbyStore: Encodable { let name: String; let brand: String; let distanceM: Double }
        struct Ideas: Encodable {
            let ingredients: [String]
            let goal: PantryCooking.Goal
            let servings = 2
            let language: String
            let stores: [NearbyStore]
        }
        struct Response: Decodable { let recipes: [PantryCooking.Idea]; let estimated: Bool }

        let names = ingredients.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        guard session.server == server, session.user.role == "athlete", (1...30).contains(names.count),
              names.allSatisfy({ (1...60).contains($0.unicodeScalars.count) }), stores.count <= 20 else {
            throw ClubError.invalidResponse
        }
        let body = Ideas(ingredients: names, goal: goal, language: language == "bg" ? "bg" : "en",
                         stores: stores.map { NearbyStore(name: $0.name, brand: $0.brand, distanceM: $0.distanceM) })
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        let result: Response = try await request("/api/me/nutrition/recipe-ideas", method: "POST", token: session.token,
                                                  body: encoder.encode(body))
        guard result.estimated, result.recipes.count <= 3,
              result.recipes.allSatisfy({ $0.servings == body.servings && !$0.ingredients.isEmpty }) else {
            throw ClubError.invalidResponse
        }
        return result.recipes
    }

    func pantryStores(latitude: Double, longitude: Double, session: ClubSession) async throws -> PantryCooking.NearbyStores {
        guard session.server == server, session.user.role == "athlete",
              let position = PantryCooking.Location(latitude: latitude, longitude: longitude) else { throw ClubError.invalidResponse }
        let response: PantryCooking.NearbyStores = try await request("/api/stores/nearby", method: "POST", token: session.token,
                                                                     body: JSONEncoder().encode(position))
        guard response.stores.count <= 20 else { throw ClubError.invalidResponse }
        return response
    }
}
