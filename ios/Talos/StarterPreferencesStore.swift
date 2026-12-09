import CryptoKit
import Foundation

/// Choices made in the Get started form. Only selected flags are kept, never free text.
public struct StarterPreferences: Codable, Equatable, Sendable {
    public enum AgeBand: String, Codable, CaseIterable, Sendable {
        case unspecified, minor, adult, older
    }

    public var age: AgeBand = .unspecified
    public var movementPlan = false
    public var foodPlan = false
    public var simpleToday = false
    public var topics: Set<StarterTopic> = []
    public var done = false

    public init() {}

    /// Movement guidance stays untracked when an eating disorder is selected.
    public var untrackedMovement: Bool { topics.contains(.eatingDisorder) }
}

/// Raw values match the Android condition keys.
public enum StarterTopic: String, Codable, CaseIterable, Identifiable, Sendable {
    case diabetes
    case foodAllergy = "food_allergy"
    case celiac
    case joints = "joint_pain"
    case pregnancy
    case eatingDisorder = "eating_disorder"
    case pressure = "hypertension"
    case kidney = "chronic_kidney_disease"
    case asthma
    case lactose = "lactose_intolerance"

    public var id: String { rawValue }
}

/// Per-account store; guests share one separate bucket. Keys hash the verified session owner.
public enum StarterPreferencesStore {
    private static func key(_ owner: String?) -> String {
        guard let owner else { return "starter.preferences.guest" }
        return "starter.preferences." + SHA256.hash(data: Data(owner.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    public static func load(owner: String?) -> StarterPreferences {
        load(owner: owner, defaults: .standard)
    }

    static func load(owner: String?, defaults: UserDefaults) -> StarterPreferences {
        defaults.data(forKey: key(owner))
            .flatMap { try? JSONDecoder().decode(StarterPreferences.self, from: $0) } ?? StarterPreferences()
    }

    static func save(_ value: StarterPreferences, owner: String?, defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(value) { defaults.set(data, forKey: key(owner)) }
    }

    static func clear(owner: String?, defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: key(owner))
    }
}
