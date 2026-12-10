import Foundation

public struct MealPhotoSuggestion: Decodable, Sendable {
    public enum Source: String, Codable, Sendable { case label, catalogue, estimate }

    public let label: String
    public let labelBg: String?
    public let foodId: Int?
    public let catalogId: String?
    public let nameEn: String?
    public let nameBg: String?
    public let grams: Double
    public let kcal: Double?
    public let proteinG: Double?
    public let carbsG: Double?
    public let fatG: Double?
    public let confidence: Double?
    public let source: Source?
}

public struct ReviewedMeal: Codable, Equatable, Sendable {
    public struct Row: Codable, Equatable, Identifiable, Sendable {
        public let id: UUID
        public var name: String
        public var grams: String
        public var picked: Bool
        public var foodId: Int?
        public var catalogId: String?
        public var kcalPer100: String
        public var proteinPer100: String
        public var carbsPer100: String
        public var fatPer100: String
        public var source: MealPhotoSuggestion.Source?
        public let confidence: Double?

        public init(_ suggestion: MealPhotoSuggestion, language: String) {
            id = UUID()
            let english = suggestion.nameEn ?? suggestion.label
            name = language == "bg" ? suggestion.nameBg ?? suggestion.labelBg ?? english : english
            grams = String(suggestion.grams)
            foodId = suggestion.foodId
            catalogId = suggestion.catalogId
            kcalPer100 = Self.per100(suggestion.kcal, from: suggestion.grams)
            proteinPer100 = Self.per100(suggestion.proteinG, from: suggestion.grams)
            carbsPer100 = Self.per100(suggestion.carbsG, from: suggestion.grams)
            fatPer100 = Self.per100(suggestion.fatG, from: suggestion.grams)
            source = suggestion.source
            confidence = suggestion.confidence
            picked = foodId != nil || catalogId != nil || (suggestion.kcal ?? 0) > 0
        }

        fileprivate init(_ suggestion: MealTextSuggestion, language: String) {
            id = UUID()
            name = suggestion.text
            grams = String(suggestion.grams)
            picked = false
            let estimate = suggestion.estimatePer100g
            kcalPer100 = String(estimate.calories)
            proteinPer100 = String(estimate.protein)
            carbsPer100 = String(estimate.carbs)
            fatPer100 = String(estimate.fat)
            source = .estimate
            confidence = nil
            if let match = suggestion.match { replace(with: match, language: language) }
        }

        public var matchesFood: Bool { foodId != nil || catalogId != nil }

        public mutating func replace(with food: NutritionDiary.Food, language: String) {
            switch food.id {
            case .stored(let id): foodId = id; catalogId = nil
            case .catalog(let id): foodId = nil; catalogId = id
            case nil: return
            }
            name = food.name(in: language) ?? name
            kcalPer100 = String(food.kcal)
            proteinPer100 = String(food.proteinG)
            carbsPer100 = String(food.carbsG)
            fatPer100 = String(food.fatG)
            source = .catalogue
            picked = true
        }

        private static func per100(_ total: Double?, from grams: Double) -> String {
            guard let total, grams > 0 else { return "" }
            return String((total * 1_000 / grams).rounded() / 10)
        }

        func payload(day: String, meal: NutritionDiary.Meal) throws -> [String: Any] {
            func number(_ string: String) -> Double? {
                Double(string.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: "."))
            }
            var json: [String: Any] = ["day": day, "meal": meal.rawValue, "client_id": id.uuidString.lowercased()]
            guard let amount = number(grams), (0.1...5_000).contains(amount) else { throw ClubError.invalidResponse }
            if let foodId, foodId > 0 {
                json["food_id"] = foodId
                json["grams"] = amount
            } else if let catalogId, !catalogId.isEmpty {
                json["catalog_id"] = catalogId
                json["grams"] = amount
            } else {
                let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
                guard (1...100).contains(name.unicodeScalars.count), let kcal = number(kcalPer100), (0...1_000).contains(kcal),
                      let protein = number(proteinPer100), let carbs = number(carbsPer100), let fat = number(fatPer100),
                      [protein, carbs, fat].allSatisfy({ (0...100).contains($0) }) else { throw ClubError.invalidResponse }
                let totals = [kcal, protein, carbs, fat].map { ($0 * amount / 10).rounded() / 10 }
                guard totals[0] <= 10_000, totals.dropFirst().allSatisfy({ $0 <= 1_000 }) else {
                    throw ClubError.invalidResponse
                }
                json["label"] = name
                for (key, value) in zip(["kcal", "protein_g", "carbs_g", "fat_g"], totals) { json[key] = value }
            }
            return json
        }
    }

    public let id: UUID
    public let day: String
    public var meal: NutritionDiary.Meal
    public var rows: [Row]

    public init(day: String, meal: NutritionDiary.Meal, suggestions: [MealPhotoSuggestion], language: String) {
        self.init(day: day, meal: meal, rows: suggestions.map { Row($0, language: language) })
    }

    fileprivate init(day: String, meal: NutritionDiary.Meal, rows: [Row]) {
        id = UUID()
        self.day = day
        self.meal = meal
        self.rows = rows
    }
}

private struct MealTextSuggestion: Decodable {
    struct Estimate: Decodable {
        let calories: Double
        let protein: Double
        let carbs: Double
        let fat: Double
    }

    struct Entry: Decodable {
        let day: String
        let meal: NutritionDiary.Meal
    }

    let text: String
    let grams: Double
    let estimatePer100g: Estimate
    let match: NutritionDiary.Food?
    let entry: Entry

    private enum CodingKeys: String, CodingKey {
        case text, grams, match, entry
        case estimatePer100g = "estimatePer100G"
    }
}

struct MealTextProposal: Decodable {
    fileprivate let items: [MealTextSuggestion]
    let estimated: Bool

    func review(day: String, meal: NutritionDiary.Meal, language: String) throws -> ReviewedMeal {
        guard estimated, items.count <= 20, items.allSatisfy({ item in
            item.entry.day == day && item.entry.meal == meal && (0.1...5_000).contains(item.grams)
                && !item.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                && (item.match == nil || item.match?.id != nil)
        }) else { throw ClubError.invalidResponse }
        return ReviewedMeal(day: day, meal: meal, rows: items.map { ReviewedMeal.Row($0, language: language) })
    }
}

public extension ClubAPI {
    func analyseMealText(_ text: String, day: String, meal: NutritionDiary.Meal,
                         language: String, session: ClubSession) async throws -> ReviewedMeal {
        struct TextRequest: Encodable { let text: String; let day: String; let meal: NutritionDiary.Meal }
        let description = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard session.server == server, session.user.role == "athlete", AthleteWeightHistory.date(day) != nil,
              (1...500).contains(description.unicodeScalars.count) else { throw ClubError.invalidResponse }
        let body = try JSONEncoder().encode(TextRequest(text: description, day: day, meal: meal))
        let result: MealTextProposal = try await request("/api/me/nutrition/ai-parse", method: "POST",
                                                         token: session.token, body: body)
        return try result.review(day: day, meal: meal, language: language)
    }

    func analyseMealPhoto(_ jpeg: Data, meal: NutritionDiary.Meal, session: ClubSession) async throws -> [MealPhotoSuggestion] {
        struct PhotoRequest: Encodable { let imageJpegBase64: String; let meal: NutritionDiary.Meal }
        struct Response: Decodable { let items: [MealPhotoSuggestion]; let meal: NutritionDiary.Meal; let estimated: Bool }
        guard session.server == server, session.user.role == "athlete", !jpeg.isEmpty, jpeg.count <= 2 * 1_024 * 1_024 else {
            throw ClubError.invalidResponse
        }
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        let photo = PhotoRequest(imageJpegBase64: jpeg.base64EncodedString(), meal: meal)
        let result: Response = try await request("/api/me/nutrition/photo", method: "POST", token: session.token,
                                                  body: encoder.encode(photo))
        guard result.meal == meal, result.estimated, result.items.count <= 15,
              result.items.allSatisfy({ (1...5_000).contains($0.grams) && !$0.label.isEmpty }) else {
            throw ClubError.invalidResponse
        }
        return result.items
    }
}
