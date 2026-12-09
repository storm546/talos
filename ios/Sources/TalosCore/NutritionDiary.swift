import Foundation

public struct NutritionDiary: Sendable {
    public enum Meal: String, CaseIterable, Identifiable, Codable, Sendable {
        case breakfast, lunch, dinner, snack

        public var id: String { rawValue }

        public static func suggested(for day: String, now: Date = .now, calendar: Calendar = .current) -> Meal {
            guard day == talosDay(now, timeZone: calendar.timeZone) else { return .breakfast }
            switch calendar.component(.hour, from: now) {
            case 5...10: return .breakfast
            case 11...14: return .lunch
            case 17...21: return .dinner
            default: return .snack
            }
        }
    }

    public struct Summary: Decodable, Sendable {
        public struct Totals: Decodable, Sendable {
            public let kcal: Double
            public let proteinG: Double
            public let carbsG: Double
            public let fatG: Double
        }

        public let athleteId: Int
        public let day: String
        public let totals: Totals
        public let byMealKcal: [String: Double]
        public let target: NutritionTarget?
    }

    public struct Entry: Decodable, Identifiable, Sendable {
        public let id: Int
        public let athleteId: Int
        public let day: String
        public let meal: Meal
        public let grams: Double?
        public let kcal: Double
        public let proteinG: Double?
        public let carbsG: Double?
        public let fatG: Double?
        public let label: String?
        let clientId: String?
        private let nameBg: String?
        private let nameEn: String?

        public var submissionID: String? { clientId }

        public func name(in language: String) -> String? {
            let names = language == "bg" ? [nameBg, nameEn] : [nameEn, nameBg]
            return names.compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
                .first { !$0.isEmpty }
        }
    }

    public struct EntryEdit: Encodable, Sendable {
        let meal: Meal
        let grams: Double?
        let label: String?
        let kcal: Double?
        let proteinG: Double?
        let carbsG: Double?
        let fatG: Double?

        public init?(entry: Entry, meal: Meal, grams: Double?, label: String, kcal: Double?,
                     protein: Double?, carbs: Double?, fat: Double?) {
            self.meal = meal
            if entry.grams != nil {
                guard let grams, grams > 0, grams <= 5_000 else { return nil }
                self.grams = grams == entry.grams ? nil : grams
                self.label = nil
                self.kcal = nil
                proteinG = nil
                carbsG = nil
                fatG = nil
            } else {
                let name = label.trimmingCharacters(in: .whitespacesAndNewlines)
                guard (1...100).contains(name.unicodeScalars.count), let kcal, (0...10_000).contains(kcal),
                      let protein, let carbs, let fat, [protein, carbs, fat].allSatisfy({ (0...1_000).contains($0) }) else { return nil }
                self.grams = nil
                self.label = name
                self.kcal = kcal
                proteinG = protein
                carbsG = carbs
                fatG = fat
            }
        }
    }

    public struct RecentMeal: Identifiable, Sendable {
        public let day: String
        public let meal: Meal
        public let entries: [Entry]

        public var id: Meal { meal }

        static func latest(in rows: [Entry], pageSize: Int) -> [RecentMeal] {
            // A full page may end midway through a day. Exclude that day from the previews.
            let complete = rows.count == pageSize ? rows.filter { $0.day != rows.last?.day } : rows
            var seen = Set<Meal>()
            return complete.compactMap { row in
                guard seen.insert(row.meal).inserted else { return nil }
                let entries = complete.filter { $0.day == row.day && $0.meal == row.meal }
                return RecentMeal(day: row.day, meal: row.meal, entries: Array(entries.reversed()))
            }
        }
    }

    public struct Food: Decodable, Identifiable, Sendable {
        public enum Reference: Hashable, Sendable {
            case stored(Int)
            case catalog(String)
        }

        public struct Serving: Decodable, Identifiable, Sendable {
            public let label: String
            public let grams: Double
            public let unit: String?
            public var id: String { label }
        }

        private let storedId: Int?
        private let catalogId: String?
        private let nameBg: String?
        private let nameEn: String?
        public let brand: String?
        public let barcode: String?
        public let source: String?
        public let clubId: Int?
        public let ownerId: Int?
        public let kcal: Double
        public let proteinG: Double
        public let carbsG: Double
        public let fatG: Double
        public let lastGrams: Double?
        public let lastServingLabel: String?
        public let lastQuantity: Double?
        private let servings: [Serving]?

        private enum CodingKeys: String, CodingKey {
            case storedId = "id"
            case catalogId, nameBg, nameEn, brand, barcode, source, clubId, ownerId, kcal, proteinG, carbsG, fatG
            case lastGrams, lastServingLabel, lastQuantity, servings
        }

        init(recipe: NutritionRecipe) {
            storedId = recipe.foodId
            catalogId = nil
            nameBg = recipe.name
            nameEn = recipe.name
            brand = nil
            barcode = nil
            source = "recipe"
            clubId = recipe.clubId
            ownerId = recipe.ownerId
            kcal = recipe.per100g.kcal
            proteinG = recipe.per100g.proteinG
            carbsG = recipe.per100g.carbsG
            fatG = recipe.per100g.fatG
            lastGrams = nil
            lastServingLabel = nil
            lastQuantity = nil
            servings = [Serving(label: "100 g", grams: 100, unit: nil),
                        Serving(label: "serving", grams: recipe.servingGrams, unit: "serving"),
                        Serving(label: "recipe", grams: recipe.totalGrams, unit: "recipe")]
        }

        public var id: Reference? {
            if let storedId, storedId > 0 { return .stored(storedId) }
            if let catalogId, !catalogId.isEmpty { return .catalog(catalogId) }
            return nil
        }

        public var portions: [Serving] {
            var labels = Set<String>()
            return (servings ?? []).filter {
                !$0.label.isEmpty && $0.grams.isFinite && $0.grams > 0 && labels.insert($0.label).inserted
            }
        }

        public func name(in language: String) -> String? {
            let names = language == "bg" ? [nameBg, nameEn] : [nameEn, nameBg]
            return names.compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
                .first { !$0.isEmpty }
        }
    }

    public struct FoodLogWrite: Codable, Sendable {
        public let day: String
        public let meal: Meal
        public let grams: Double
        public let servingLabel: String?
        public let quantity: Double?
        let clientId: String
        private let foodId: Int?
        private let catalogId: String?

        public var submissionID: String { clientId }

        public init?(day: String, meal: Meal, food: Food, amount: Double, serving: Food.Serving?) {
            let grams = amount * (serving?.grams ?? 1)
            guard grams.isFinite, grams > 0, grams <= 5_000,
                  serving == nil || amount <= 100,
                  let reference = food.id else { return nil }
            self.day = day
            self.meal = meal
            self.grams = grams
            servingLabel = serving?.label
            quantity = serving == nil ? nil : amount
            clientId = UUID().uuidString.lowercased()
            switch reference {
            case .stored(let id):
                foodId = id
                catalogId = nil
            case .catalog(let id):
                foodId = nil
                catalogId = id
            }
        }

        func payload() throws -> Data {
            let encoder = JSONEncoder()
            encoder.keyEncodingStrategy = .convertToSnakeCase
            return try encoder.encode(self)
        }
    }

    public let summary: Summary
    public let meals: [Meal: [Entry]]

    init(summary: Summary, entries: [Entry]) {
        self.summary = summary
        self.meals = Dictionary(grouping: entries, by: \.meal)
    }
}

public extension ClubAPI {
    func editNutritionEntry(_ entry: NutritionDiary.Entry, change: NutritionDiary.EntryEdit,
                            session: ClubSession) async throws {
        guard session.server == server, session.user.role == "athlete", entry.id > 0,
              entry.athleteId == session.user.id else { throw ClubError.invalidResponse }
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        let receipt: NutritionDiary.Entry = try await request("/api/food-logs/\(entry.id)", method: "PATCH",
            token: session.token, body: encoder.encode(change))
        guard receipt.id == entry.id, receipt.athleteId == entry.athleteId, receipt.day == entry.day,
              receipt.meal == change.meal else { throw ClubError.invalidResponse }
    }

    func recentNutritionMeals(before day: String, session: ClubSession) async throws -> [NutritionDiary.RecentMeal] {
        guard session.server == server, session.user.role == "athlete", let target = AthleteWeightHistory.date(day) else {
            throw ClubError.invalidResponse
        }
        let first = talosDay(target.addingTimeInterval(-14 * 86_400), timeZone: .gmt)
        let last = talosDay(target.addingTimeInterval(-86_400), timeZone: .gmt)
        let pageSize = 100
        let rows: [NutritionDiary.Entry] = try await request("/api/food-logs", token: session.token, query: [
            URLQueryItem(name: "from", value: first), URLQueryItem(name: "to", value: last),
            URLQueryItem(name: "limit", value: String(pageSize))
        ])
        guard rows.count <= pageSize, Set(rows.map(\.id)).count == rows.count,
              rows.allSatisfy({ $0.athleteId == session.user.id && (first...last).contains($0.day) && $0.id > 0 }) else {
            throw ClubError.invalidResponse
        }
        return NutritionDiary.RecentMeal.latest(in: rows, pageSize: pageSize)
    }

    func foods(query: String, meal: NutritionDiary.Meal, offset: Int,
               session: ClubSession) async throws -> [NutritionDiary.Food] {
        guard session.server == server, session.user.role == "athlete" else {
            throw ClubError.invalidResponse
        }
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let found: [NutritionDiary.Food]
        if term.isEmpty {
            found = try await request("/api/foods/recent", token: session.token,
                                      query: [URLQueryItem(name: "meal", value: meal.rawValue)])
        } else {
            let query = term.unicodeScalars.prefix(100).reduce(into: "") { $0.unicodeScalars.append($1) }
            found = try await request("/api/foods", token: session.token, query: [
                URLQueryItem(name: "q", value: query),
                URLQueryItem(name: "limit", value: "20"),
                URLQueryItem(name: "offset", value: String(offset))
            ])
        }
        var seen = Set<NutritionDiary.Food.Reference>()
        return found.filter { food in
            guard let reference = food.id else { return false }
            return seen.insert(reference).inserted
        }
    }

    func nutritionDiary(day: String, session: ClubSession) async throws -> NutritionDiary {
        guard session.server == server, session.user.role == "athlete" else {
            throw ClubError.invalidResponse
        }
        let athlete = session.user.id
        async let summary: NutritionDiary.Summary = request(
            "/api/athletes/\(athlete)/nutrition/summary", token: session.token,
            query: [URLQueryItem(name: "day", value: day)]
        )

        let pageSize = 100
        var offset = 0
        var seen = Set<Int>()
        var entries: [NutritionDiary.Entry] = []
        while true {
            try Task.checkCancellation()
            let page: [NutritionDiary.Entry] = try await request("/api/food-logs", token: session.token, query: [
                URLQueryItem(name: "from", value: day),
                URLQueryItem(name: "to", value: day),
                URLQueryItem(name: "limit", value: String(pageSize)),
                URLQueryItem(name: "offset", value: String(offset))
            ])
            guard page.allSatisfy({ $0.athleteId == athlete && $0.day == day }) else {
                throw ClubError.invalidResponse
            }
            entries.append(contentsOf: page.filter { seen.insert($0.id).inserted })
            if page.count < pageSize { break }
            offset += page.count
        }

        let totals = try await summary
        guard totals.athleteId == athlete, totals.day == day else {
            throw ClubError.invalidResponse
        }
        return NutritionDiary(summary: totals, entries: entries)
    }
}

public extension ClubAPI {
    func deleteNutritionEntry(_ entry: NutritionDiary.Entry, day: String, session: ClubSession) async throws {
        guard session.server == server, session.user.role == "athlete", session.user.id > 0,
              entry.id > 0, entry.athleteId == session.user.id, entry.day == day else {
            throw ClubError.invalidResponse
        }
        try await requestWithoutResponse("/api/food-logs/\(entry.id)", method: "DELETE", token: session.token)
    }

    func completeNutritionDay(_ day: String, session: ClubSession) async throws {
        struct Receipt: Decodable {
            let athleteId: Int
            let day: String
            let status: String
        }
        let path = try nutritionDayCompletionPath(day, session: session)
        let receipt: Receipt = try await request(path, method: "PUT", token: session.token)
        guard receipt.athleteId == session.user.id, receipt.day == day, receipt.status == "complete" else {
            throw ClubError.invalidResponse
        }
    }

    func reopenNutritionDay(_ day: String, session: ClubSession) async throws {
        let path = try nutritionDayCompletionPath(day, session: session)
        try await requestWithoutResponse(path, method: "DELETE", token: session.token)
    }

    internal func nutritionDayCompletionPath(_ day: String, session: ClubSession) throws -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withFullDate]
        formatter.timeZone = .gmt
        guard session.server == server, session.user.role == "athlete", session.user.id > 0,
              day.utf8.count == 10, let date = formatter.date(from: day), formatter.string(from: date) == day else {
            throw ClubError.invalidResponse
        }
        return "/api/me/nutrition/days/\(day)/complete"
    }
}
