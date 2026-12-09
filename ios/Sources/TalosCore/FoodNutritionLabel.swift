import Foundation

public struct FoodNutritionLabel: Sendable {
    public enum Basis: String, CaseIterable, Identifiable, Sendable {
        case per100Grams, per100Milliliters, perServing

        public var id: String { rawValue }
        private var quantity: Double { self == .perServing ? 1 : 100 }
        fileprivate var maximumPortion: Double { self == .perServing ? 100 : 5_000 }

        fileprivate func multiplier(for amount: Double) -> Double { amount / quantity }
    }

    public struct Portion: Equatable, Sendable {
        public let kcal: Double
        public let protein: Double
        public let carbs: Double
        public let fat: Double
    }

    public var basis: Basis?
    public var kcal: Double?
    public var protein: Double?
    public var carbs: Double?
    public var fat: Double?

    public init(basis: Basis? = nil, kcal: Double? = nil, protein: Double? = nil,
                carbs: Double? = nil, fat: Double? = nil) {
        self.basis = basis
        self.kcal = kcal
        self.protein = protein
        self.carbs = carbs
        self.fat = fat
    }

    public var hasValues: Bool { kcal != nil || protein != nil || carbs != nil || fat != nil }

    public func portion(amount: Double) -> Portion? {
        guard let basis, amount > 0, amount <= basis.maximumPortion,
              let kcal, let protein, let carbs, let fat,
              (0...10_000).contains(kcal), [protein, carbs, fat].allSatisfy({ (0...1_000).contains($0) }),
              basis == .perServing || (kcal <= 1_000 && [protein, carbs, fat].allSatisfy({ $0 <= 100 })) else { return nil }
        let multiplier = basis.multiplier(for: amount)
        let values = [kcal, protein, carbs, fat].map { ($0 * multiplier * 10).rounded() / 10 }
        guard values[0] <= 10_000, values.dropFirst().allSatisfy({ $0 <= 1_000 }) else { return nil }
        return Portion(kcal: values[0], protein: values[1], carbs: values[2], fat: values[3])
    }

    /// Reads only unambiguous rows. Review can supply missing measurements or select the label's serving basis.
    public static func read(rows: [String]) -> FoodNutritionLabel {
        let lines = rows.map {
            $0.lowercased().replacingOccurrences(of: "\u{00a0}", with: " ")
                .replacingOccurrences(of: "\u{202f}", with: " ")
        }
        let header = lines.compactMap(columns).max { $0.count < $1.count } ?? []
        let basis = header.first(where: { $0 != .perServing }) ?? header.first
        let column = basis.flatMap { header.firstIndex(of: $0) } ?? 0
        let count = max(1, header.count)
        return FoodNutritionLabel(basis: basis, kcal: read(.energy, lines: lines, column: column, count: count),
                                  protein: read(.protein, lines: lines, column: column, count: count),
                                  carbs: read(.carbs, lines: lines, column: column, count: count),
                                  fat: read(.fat, lines: lines, column: column, count: count))
    }

    private enum Nutrient: CaseIterable {
        case energy, protein, carbs, fat

        var pattern: String {
            let names: String
            switch self {
            case .energy: names = "energy|calories|енергия|енергийна стойност|калории"
            case .protein: names = "proteins?|белтъци|белтъчини|протеини?"
            case .carbs: names = "(?:total )?carbohydrates?|carbs|въглехидрати"
            case .fat: names = "(?:total )?fats?|мазнини"
            }
            return #"^\s*(?:"# + names + #")(?!\p{L})"#
        }
        var maximum: Double { self == .energy ? 10_000 : 1_000 }
    }

    private static let number = #"(?:[0-9]{1,3}(?:[ '\u2019][0-9]{3})+|[0-9]+)(?:[.,][0-9]+)?"#
    private static let kcalUnit = #"(?:kcal|ккал|калории|cal\b)"#
    private static let kjUnit = #"(?:kj|кдж)"#

    private static func columns(_ line: String) -> [Basis]? {
        guard !Nutrient.allCases.contains(where: { line.range(of: $0.pattern, options: .regularExpression) != nil }) else {
            return nil
        }
        let headings: [(Basis, String)] = [
            (.per100Grams, #"(?:^|\||per\s+|for\s+|на\s+|за\s+)\s*100\s*(?:g|г|grams?|грама)(?!\p{L})"#),
            (.per100Milliliters, #"(?:^|\||per\s+|for\s+|на\s+|за\s+)\s*100\s*(?:ml|мл|milliliters?|милилитра)(?!\p{L})"#),
            (.perServing, #"(?:per\s+(?:serving|portion)|на\s+порция|за\s+порция)"#),
        ]
        let found = headings.compactMap { heading -> (Basis, String.Index)? in
            line.range(of: heading.1, options: .regularExpression).map { (heading.0, $0.lowerBound) }
        }
        return found.isEmpty ? nil : found.sorted { $0.1 < $1.1 }.map(\.0)
    }

    private static func read(_ nutrient: Nutrient, lines: [String], column: Int, count: Int) -> Double? {
        var values = Set<Double>()
        for line in lines {
            guard let match = line.range(of: nutrient.pattern, options: .regularExpression) else { continue }
            let remainder = String(line[match.upperBound...])
            guard !remainder.contains("<"), !remainder.contains("less than"), !remainder.contains("по-малко") else { continue }
            let entries: [Double]
            if nutrient == .energy {
                entries = energy(remainder, heading: String(line[match]))
            } else {
                guard remainder.range(of: #"\b(?:mg|мг|kg|кг)\b"#, options: .regularExpression) == nil else { continue }
                // Skip the separate daily-value column when it is marked as a percentage.
                entries = numbers(in: remainder.replacingOccurrences(of: number + #"\s*%"#, with: "",
                                                                       options: .regularExpression), pattern: number)
            }
            guard entries.count == count, (0...nutrient.maximum).contains(entries[column]) else { continue }
            values.insert(entries[column])
        }
        return values.count == 1 ? values.first : nil
    }

    private static func energy(_ line: String, heading: String) -> [Double] {
        for (unit, divisor) in [(kcalUnit, 1.0), (kjUnit, 4.184)] {
            let afterNumbers = numbers(in: line, pattern: "(" + number + ")\\s*" + unit, group: 1)
            if !afterNumbers.isEmpty { return afterNumbers.map { $0 / divisor } }
        }
        if heading.contains("calories") || heading.contains("калории") ||
            (line.range(of: kcalUnit, options: .regularExpression) != nil &&
             line.range(of: kjUnit, options: .regularExpression) == nil) {
            return numbers(in: line, pattern: number)
        }
        if line.range(of: kjUnit, options: .regularExpression) != nil,
           line.range(of: kcalUnit, options: .regularExpression) == nil {
            return numbers(in: line, pattern: number).map { $0 / 4.184 }
        }
        return []
    }

    private static func numbers(in text: String, pattern: String, group: Int = 0) -> [Double] {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let range = NSRange(text.startIndex..., in: text)
        return regex.matches(in: text, range: range).compactMap {
            Range($0.range(at: group), in: text).flatMap {
                Double(text[$0].filter { $0 != " " && $0 != "'" && $0 != "’" }
                    .replacingOccurrences(of: ",", with: "."))
            }
        }
    }
}
