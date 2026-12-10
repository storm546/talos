import Foundation

/// A built-in exercise from the offline guide library shared with Android (`exercise-guides.json`).
public struct ExerciseGuide: Decodable, Equatable, Identifiable, Sendable {
    public struct Instructions: Decodable, Equatable, Sendable {
        public let setup: String
        public let steps: [String]
        public let mistakes: [String]
        public let easier: String
        public let harder: String
    }

    private struct Written: Decodable, Equatable, Sendable {
        let en: Instructions
        let bg: Instructions
    }

    public let name: String
    public let nameEn: String
    public let equipment: String
    public let measure: String
    public let movement: String
    public let required: [String]
    public let musclesPrimary: [String]
    public let musclesSecondary: [String]
    public let cuesBg: [String]
    public let cuesEn: [String]
    public let diagram: String?
    private let guide: Written

    public var id: String { name }

    /// English only for "en"; every other language shows the Bulgarian name.
    public func title(language: String) -> String { language == "en" ? nameEn : name }

    public func instructions(language: String) -> Instructions { language == "en" ? guide.en : guide.bg }

    public func cues(language: String) -> [String] {
        let (own, other) = language == "en" ? (cuesEn, cuesBg) : (cuesBg, cuesEn)
        return own.isEmpty ? other : own
    }
}

public struct ExerciseGuideLibrary: Sendable {
    public struct DuplicateIdentifier: Error, Equatable { public let identifier: String }

    public let entries: [ExerciseGuide]
    private let byIdentifier: [String: ExerciseGuide]

    public init(data: Data) throws {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        entries = try decoder.decode([ExerciseGuide].self, from: data)
        var seen: [String: ExerciseGuide] = [:]
        for entry in entries {
            for identifier in Set([entry.name, entry.nameEn]) {
                if seen.updateValue(entry, forKey: identifier) != nil { throw DuplicateIdentifier(identifier: identifier) }
            }
        }
        byIdentifier = seen
    }

    /// Looks up by the Bulgarian or English name.
    public func guide(named name: String) -> ExerciseGuide? { byIdentifier[name] }

    /// Up to three other exercises with the same movement and a shared primary muscle that fit the kit.
    /// More shared primary muscles first, then fewer required items; library order breaks ties.
    /// A nil kit means any equipment.
    public func alternatives(to guide: ExerciseGuide, availableEquipment: Set<String>? = nil) -> [ExerciseGuide] {
        let primary = Set(guide.musclesPrimary)
        let overlap = { (entry: ExerciseGuide) in entry.musclesPrimary.filter(primary.contains).count }
        return entries.enumerated().filter { _, entry in
            entry.id != guide.id && entry.movement == guide.movement && overlap(entry) > 0
                && (availableEquipment.map { Set(entry.required).isSubset(of: $0) } ?? true)
        }.sorted { a, b in
            let (x, y) = (overlap(a.element), overlap(b.element))
            if x != y { return x > y }
            if a.element.required.count != b.element.required.count { return a.element.required.count < b.element.required.count }
            return a.offset < b.offset
        }.prefix(3).map(\.element)
    }
}
