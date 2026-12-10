import Foundation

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

    private static func key(owner: String?) -> String { "gymEquipment.\(owner ?? "guest")" }

    /// nil when this owner has never saved a list.
    public static func saved(owner: String?, defaults: UserDefaults = .standard) -> Set<String>? {
        (defaults.stringArray(forKey: key(owner: owner))).map { Set($0).intersection(known) }
    }

    public static func save(_ kit: Set<String>, owner: String?, defaults: UserDefaults = .standard) {
        defaults.set(canonical(Array(kit)), forKey: key(owner: owner))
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
