import Foundation

public enum FoodBarcode {
    public static func isValid(_ code: String) -> Bool {
        (8...14).contains(code.utf8.count) && code.utf8.allSatisfy { (48...57).contains($0) }
    }

    public static func capturedDigits(_ value: String, isEAN13: Bool) -> String? {
        guard isValid(value) else { return nil }
        // AVFoundation represents UPC-A as EAN-13 with a leading zero.
        if isEAN13, value.count == 13, value.hasPrefix("0") { return String(value.dropFirst()) }
        return value
    }

    public struct NewFood: Encodable, Sendable {
        private struct Serving: Encodable, Sendable {
            let label: String
            let grams: Double
        }

        public let barcode: String
        private let nameBg: String
        private let nameEn: String
        private let brand: String
        private let kcal: Double
        private let proteinG: Double
        private let carbsG: Double
        private let fatG: Double
        private let fibreG: Double
        private let servings: [Serving]

        public init?(barcode: String, name: String, englishName: String, brand: String, kcal: Double,
                     protein: Double, carbs: Double, fat: Double, fibre: Double,
                     serving: String, servingGrams: Double?) {
            let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
            let english = englishName.trimmingCharacters(in: .whitespacesAndNewlines)
            let brand = brand.trimmingCharacters(in: .whitespacesAndNewlines)
            let serving = serving.trimmingCharacters(in: .whitespacesAndNewlines)
            guard FoodBarcode.isValid(barcode), (1...100).contains(name.unicodeScalars.count),
                  english.unicodeScalars.count <= 200, brand.unicodeScalars.count <= 100,
                  (0...1_000).contains(kcal), [protein, carbs, fat, fibre].allSatisfy({ (0...100).contains($0) }) else {
                return nil
            }
            var servings = [Serving(label: "100 g", grams: 100)]
            if !serving.isEmpty {
                guard serving != "100 g", serving.unicodeScalars.count <= 60,
                      let grams = servingGrams, grams > 0, grams <= 5_000 else { return nil }
                servings.append(Serving(label: serving, grams: grams))
            } else if servingGrams != nil {
                return nil
            }
            self.barcode = barcode
            self.nameBg = name
            self.nameEn = english
            self.brand = brand
            self.kcal = kcal
            proteinG = protein
            carbsG = carbs
            fatG = fat
            fibreG = fibre
            self.servings = servings
        }

        func payload() throws -> Data {
            let encoder = JSONEncoder()
            encoder.keyEncodingStrategy = .convertToSnakeCase
            return try encoder.encode(self)
        }
    }
}

public extension ClubAPI {
    func food(barcode: String, session: ClubSession) async throws -> NutritionDiary.Food? {
        guard server == session.server, session.user.role == "athlete", FoodBarcode.isValid(barcode) else {
            throw ClubError.invalidResponse
        }
        do {
            let food: NutritionDiary.Food = try await request("/api/foods/barcode/\(barcode)", token: session.token)
            guard case .stored? = food.id, food.barcode == barcode,
                  food.ownerId.map({ $0 == session.user.id }) ?? (food.clubId == nil || food.clubId == session.user.clubId) else {
                throw ClubError.invalidResponse
            }
            return food
        } catch ClubError.http(404) {
            return nil
        }
    }

    func createBarcodeFood(_ draft: FoodBarcode.NewFood, session: ClubSession) async throws -> NutritionDiary.Food {
        guard server == session.server, session.user.role == "athlete" else { throw ClubError.invalidResponse }
        let food: NutritionDiary.Food = try await request("/api/foods", method: "POST", token: session.token,
                                                         body: draft.payload())
        guard case .stored? = food.id, food.barcode == draft.barcode,
              food.ownerId == session.user.id, food.clubId == session.user.clubId else { throw ClubError.invalidResponse }
        return food
    }
}
