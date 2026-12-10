import Foundation

/// Weekly muscle load behind the Today figure. A set counts 1 for each direct muscle of its exercise and 0.5 for
/// each assisting one; the total falls on a five-step scale (0 none, 1 under 5, 2 under 10, 3 up to 20, 4 above).
public struct TodayMuscleFigure: Decodable, Sendable {
    public struct Exercise: Decodable, Sendable, Equatable {
        public let name: String
        public let nameEn: String?
    }

    public struct Muscle: Identifiable, Sendable, Equatable {
        public let id: String
        public let direct: Int
        public let assisting: Int
        public let exercises: [Exercise]

        public init(id: String, direct: Int = 0, assisting: Int = 0, exercises: [Exercise] = []) {
            self.id = id
            self.direct = max(direct, 0)
            self.assisting = max(assisting, 0)
            self.exercises = exercises
        }

        public var exposure: Double { Double(direct) + Double(assisting) * 0.5 }

        public var level: Int {
            switch exposure {
            case ...0: 0
            case ..<5: 1
            case ..<10: 2
            case ...20: 3
            default: 4
            }
        }
    }

    /// Catalogue muscle to the anatomical region that draws it.
    private static let regions = [
        "chest": "chest", "front_delts": "deltoids", "side_delts": "deltoids", "rear_delts": "deltoids",
        "traps": "trapezius", "lats": "upper-back", "upper_back": "upper-back", "lower_back": "lower-back",
        "biceps": "biceps", "triceps": "triceps", "forearms": "forearm", "abs": "abs", "obliques": "obliques",
        "glutes": "gluteal", "abductors": "gluteal", "quads": "quadriceps", "hamstrings": "hamstring",
        "adductors": "adductors", "calves": "calves", "neck": "neck",
    ]

    private static func region(_ muscle: String, back: Bool) -> String? {
        if (back && muscle == "front_delts") || (!back && muscle == "rear_delts") { return nil }
        return regions[muscle]
    }

    public let sex: String?
    /// Muscles with logged sets or exercises, in catalogue order.
    public let muscles: [Muscle]

    private enum CodingKeys: String, CodingKey { case sex, sets, assistingSets, exercises }

    /// A count that reads as nil instead of failing the whole Today response.
    private struct Lossy<Value: Decodable>: Decodable {
        let value: Value?
        init(from decoder: Decoder) { value = try? decoder.singleValueContainer().decode(Value.self) }
    }

    /// The decoder's snake-case strategy also rewrites dictionary keys, so compare without case or underscores.
    private static func catalogue(_ key: String) -> String? {
        let flat = key.replacingOccurrences(of: "_", with: "").lowercased()
        return regions.keys.first { $0.replacingOccurrences(of: "_", with: "") == flat }
    }

    public init(from decoder: Decoder) throws {
        guard let fields = try? decoder.container(keyedBy: CodingKeys.self) else {
            sex = nil
            muscles = []
            return
        }
        sex = (try? fields.decodeIfPresent(String.self, forKey: .sex)) ?? nil
        func counts(_ key: CodingKeys) -> [String: Int] {
            let raw = (try? fields.decodeIfPresent([String: Lossy<Int>].self, forKey: key)) ?? nil
            return (raw ?? [:]).reduce(into: [:]) { result, entry in
                if let id = Self.catalogue(entry.key), let n = entry.value.value, n > 0 { result[id] = n }
            }
        }
        let direct = counts(.sets), assisting = counts(.assistingSets)
        let listed = (try? fields.decodeIfPresent([String: [Lossy<Exercise>]].self, forKey: .exercises)) ?? nil
        var exercises: [String: [Exercise]] = [:]
        for (key, list) in listed ?? [:] {
            guard let id = Self.catalogue(key) else { continue }
            exercises[id] = list.compactMap(\.value).filter { !$0.name.isEmpty }.prefix(5).map { $0 }
        }
        muscles = Self.regions.keys.sorted().compactMap { id in
            guard direct[id] != nil || assisting[id] != nil || exercises[id]?.isEmpty == false else { return nil }
            return Muscle(id: id, direct: direct[id] ?? 0, assisting: assisting[id] ?? 0, exercises: exercises[id] ?? [])
        }
    }

    /// The most-loaded muscle drawn as this region on the given side.
    public func level(region: String, back: Bool) -> Int {
        muscles(region: region, back: back).map(\.level).max() ?? 0
    }

    /// Every catalogue muscle drawn as this region, most exposed first; untrained ones are empty.
    public func muscles(region: String, back: Bool) -> [Muscle] {
        Self.regions.keys.filter { Self.region($0, back: back) == region }.sorted().map { id in
            muscles.first { $0.id == id } ?? Muscle(id: id)
        }.sorted { $0.exposure > $1.exposure }
    }
}
