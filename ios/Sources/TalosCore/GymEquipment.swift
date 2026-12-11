import Foundation
#if os(iOS)
import Observation
#endif

/// The user's own gym kit: manual picks merged with labels read from photos, saved per account (or per guest).
public enum GymEquipment {
    /// Canonical kit ids used by the exercise guides, in display order.
    public static let known: [String] = [
        "dumbbell", "pullup_bar", "barbell", "rack", "bench", "machine", "cable", "dip_bars", "kettlebell",
        "smith", "band", "trap_bar", "ez_bar", "low_bar", "jump_rope", "rower", "assisted_station",
        "wearable_weights", "back_extension", "treadmill", "exercise_bike", "elliptical",
    ]
    public static let maxPhotos = 4

    /// Response of `POST /api/me/equipment/photo`. Unknown labels are dropped, repeats collapse.
    public struct Labels: Decodable, Equatable, Sendable {
        public let equipment: [String]

        public init(from decoder: Decoder) throws {
            let raw = try decoder.container(keyedBy: Key.self).decode([String].self, forKey: .equipment)
            equipment = GymEquipment.canonical(raw)
        }

        private enum Key: String, CodingKey { case equipment }
    }

    public static func canonical(_ labels: [String]) -> [String] {
        let wanted = Set(labels)
        return known.filter(wanted.contains)
    }

    /// Manual draft plus every label found in photos. Nothing is saved here.
    public static func merge(draft: Set<String>, labels: [[String]]) -> Set<String> {
        draft.union(labels.flatMap { $0 }).intersection(known)
    }

    public struct PhotoReview {
        public let remaining: [Data]
        public let equipment: Set<String>

        public func applying(to draft: Set<String>, deselected: Set<String>) -> Set<String> {
            draft.union(equipment.subtracting(deselected))
        }
    }

    /// Keep only unread JPEGs for the user's next attempt. An empty recognition is a successful read.
    @MainActor
    public static func readPhotos(_ photos: [Data], using read: (Data) async throws -> [String]) async throws -> PhotoReview {
        var remaining: [Data] = []
        var equipment: Set<String> = []
        for jpeg in photos {
            try Task.checkCancellation()
            do {
                equipment.formUnion(canonical(try await read(jpeg)))
            } catch is CancellationError {
                throw CancellationError()
            } catch ClubError.http(401) {
                throw ClubError.http(401)
            } catch {
                remaining.append(jpeg)
            }
        }
        try Task.checkCancellation()
        return PhotoReview(remaining: remaining, equipment: equipment)
    }

    /// Whole-word phrases printed on gym machines and signs (English and Bulgarian). Generic words such as
    /// "machine", "bar" or "weights" are deliberately absent so "rowing machine" never means "machine".
    static let aliases: [String: [String]] = [
        "dumbbell": ["dumbbell", "dumbbells", "dumb bell", "dumb bells", "дъмбел", "дъмбели", "гира дъмбел"],
        "pullup_bar": ["pull up bar", "pullup bar", "chin up bar", "лост за набиране"],
        "barbell": ["barbell", "barbells", "olympic barbell", "щанга", "щанги"],
        "rack": ["squat rack", "power rack", "half rack", "стойка за клекове", "стойка за щанга"],
        "bench": ["weight bench", "bench press", "flat bench", "incline bench", "adjustable bench", "лежанка", "пейка за лежанка"],
        "cable": ["cable crossover", "cable machine", "cable station", "lat pulldown", "скрипец", "кабелен кросоувър"],
        "dip_bars": ["dip bars", "dip station", "parallel bars", "успоредка", "успоредки"],
        "kettlebell": ["kettlebell", "kettlebells", "kettle bell", "пудовка", "пудовки"],
        "smith": ["smith machine", "смит машина"],
        "band": ["resistance band", "resistance bands", "ластик", "ластици"],
        "trap_bar": ["trap bar", "hex bar", "трап лост"],
        "ez_bar": ["ez bar", "curl bar", "крив лост"],
        "jump_rope": ["jump rope", "skipping rope", "въже за скачане"],
        "rower": ["rowing machine", "rower", "row ergometer", "гребен ергометър", "гребна машина", "гребен тренажор"],
        "assisted_station": ["assisted pull up", "assisted dip", "асистирани набирания"],
        "back_extension": ["back extension", "hyperextension", "roman chair", "гръбни разгъвания", "хиперекстензия"],
        "treadmill": ["treadmill", "treadmills", "бягаща пътека", "пътека за бягане"],
        "exercise_bike": ["exercise bike", "stationary bike", "spin bike", "spinning bike", "upright bike", "recumbent bike", "велоергометър", "велотренажор", "колело за трениране"],
        "elliptical": ["elliptical", "cross trainer", "кростренажор", "елиптичен тренажор"],
    ]

    /// Lowercase, strip accents, and turn every non letter/digit run into one space.
    static func normalized(_ text: String) -> String {
        let folded = text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en"))
        let words = folded.unicodeScalars.map { CharacterSet.alphanumerics.contains($0) ? Character($0) : " " }
        return String(words).split(separator: " ").joined(separator: " ")
    }

    /// Kit ids named in recognised text lines. Only whole words match; no text means no equipment.
    public static func detect(inText lines: [String]) -> [String] {
        let text = " " + normalized(lines.joined(separator: " ")) + " "
        let hits = aliases.filter { $0.value.contains { text.contains(" " + normalized($0) + " ") } }
        return canonical(Array(hits.keys))
    }

    private static func key(owner: String?) -> String { "gymEquipment.\(owner ?? "guest")" }

    /// nil when this owner has never saved a list.
    public static func saved(owner: String?, defaults: UserDefaults = .standard) -> Set<String>? {
        (defaults.stringArray(forKey: key(owner: owner))).map { Set($0).intersection(known) }
    }

    public static func save(_ kit: Set<String>, owner: String?, defaults: UserDefaults = .standard) {
        defaults.set(canonical(Array(kit)), forKey: key(owner: owner))
    }
}

public enum EquipmentPreset: String, CaseIterable, Identifiable, Sendable {
    case any, home, bodyweight, gym, mine

    public var id: Self { self }

    /// nil means every exercise qualifies. Matches the Android presets.
    var kit: Set<String>? {
        switch self {
        case .any: nil
        case .home: ["dumbbell", "pullup_bar"]
        case .bodyweight: []
        case .gym: [
            "dumbbell", "pullup_bar", "barbell", "rack", "bench", "machine", "cable", "dip_bars", "kettlebell",
            "smith", "band", "trap_bar", "ez_bar", "low_bar", "jump_rope", "rower", "assisted_station",
            "wearable_weights", "back_extension", "treadmill", "exercise_bike", "elliptical",
        ]
        case .mine: nil
        }
    }
}

// The library and open guide details observe the same profile-specific selection.
#if os(iOS)
@Observable
#endif
@MainActor
public final class ExerciseEquipmentFilters {
    public struct Selection {
        public let preset: EquipmentPreset
        public let kit: Set<String>?
    }

    public static let shared = ExerciseEquipmentFilters()
    private static let legacyKey = "exerciseGuide.equipmentPreset"
    private let defaults: UserDefaults
    private var selections: [String: Selection] = [:]

    public init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    public func selection(owner: String?) -> Selection {
        let key = Self.legacyKey + "." + (owner ?? "guest")
        if let current = selections[key] { return current }
        let saved = GymEquipment.saved(owner: owner, defaults: defaults)
        let scoped = defaults.string(forKey: key).flatMap(EquipmentPreset.init(rawValue:))
        let legacy = defaults.string(forKey: Self.legacyKey).flatMap(EquipmentPreset.init(rawValue:))
        // An older device-wide preset has no owner. Only inherit "mine" if this profile has a kit.
        let inherited = legacy == .mine && saved == nil ? .any : legacy
        let preset = scoped ?? inherited ?? (saved == nil ? .any : .mine)
        return Selection(preset: preset, kit: preset == .mine ? saved : preset.kit)
    }

    public func select(_ preset: EquipmentPreset, owner: String?) {
        let key = Self.legacyKey + "." + (owner ?? "guest")
        let kit = preset == .mine ? GymEquipment.saved(owner: owner, defaults: defaults) : preset.kit
        defaults.set(preset.rawValue, forKey: key)
        selections[key] = Selection(preset: preset, kit: kit)
    }

    public func save(_ kit: Set<String>, owner: String?) {
        GymEquipment.save(kit, owner: owner, defaults: defaults)
        select(.mine, owner: owner)
    }
}

public extension ClubAPI {
    /// One resized JPEG per call; the caller merges results. Returns canonical kit ids only.
    func analyseEquipmentPhoto(_ jpeg: Data, session: ClubSession) async throws -> [String] {
        struct Photo: Encodable { let imageJpegBase64: String }

        guard session.server == server, session.user.role == "athlete",
              !jpeg.isEmpty, jpeg.count <= 2 * 1_024 * 1_024 else { throw ClubError.invalidResponse }
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        let body = try encoder.encode(Photo(imageJpegBase64: jpeg.base64EncodedString()))
        let parsed: GymEquipment.Labels = try await request("/api/me/equipment/photo", method: "POST", token: session.token, body: body)
        return parsed.equipment
    }
}
