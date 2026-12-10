import Foundation

public struct NutritionTarget: Decodable, Equatable, Sendable {
    public let kcal: Int
    public let proteinG: Int?
    public let carbsG: Int?
    public let fatG: Int?

    init(kcal: Int, proteinG: Int?, carbsG: Int?, fatG: Int?) {
        self.kcal = kcal
        self.proteinG = proteinG
        self.carbsG = carbsG
        self.fatG = fatG
    }
}
