import Foundation

/// Topics a person can mark in the starter setup. Raw values are the stored
/// Android condition keys.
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

/// Local starter setup answers, mirroring the Android starter store
/// (age, movement_plan, food_plan, enabled, condition_topics, done).
/// Data only: free-text notes are not kept and nothing is matched or recommended.
public struct StarterPreferences: Codable, Equatable, Sendable {
    public enum AgeBand: String, Codable, CaseIterable, Sendable {
        case unspecified, minor, adult, older
    }

    public var age: AgeBand
    public var movementPlan: Bool
    public var foodPlan: Bool
    public var simpleToday: Bool
    public var topics: Set<StarterTopic>
    public var done: Bool

    public init() {
        age = .unspecified
        movementPlan = false
        foodPlan = false
        simpleToday = false
        topics = []
        done = false
    }

    /// Eating-disorder topic switches food and movement tracking off.
    public var untrackedMovement: Bool { topics.contains(.eatingDisorder) }

    private enum CodingKeys: String, CodingKey {
        case age
        case movementPlan = "movement_plan"
        case foodPlan = "food_plan"
        case simpleToday = "enabled"
        case topics = "condition_topics"
        case done
    }

    /// Unknown fields, wrong types and unknown topics fall back to defaults.
    public init(from decoder: Decoder) throws {
        self.init()
        guard let c = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        age = (try? c.decodeIfPresent(AgeBand.self, forKey: .age)) ?? .unspecified
        movementPlan = (try? c.decodeIfPresent(Bool.self, forKey: .movementPlan)) ?? false
        foodPlan = (try? c.decodeIfPresent(Bool.self, forKey: .foodPlan)) ?? false
        simpleToday = (try? c.decodeIfPresent(Bool.self, forKey: .simpleToday)) ?? false
        done = (try? c.decodeIfPresent(Bool.self, forKey: .done)) ?? false
        guard var rawTopics = try? c.nestedUnkeyedContainer(forKey: .topics) else { return }
        // Consume each element before attempting to decode it.
        while !rawTopics.isAtEnd, let item = try? rawTopics.superDecoder() {
            if let topic = try? StarterTopic(from: item) {
                topics.insert(topic)
            }
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(age, forKey: .age)
        try c.encode(movementPlan, forKey: .movementPlan)
        try c.encode(foodPlan, forKey: .foodPlan)
        try c.encode(simpleToday, forKey: .simpleToday)
        try c.encode(topics.map(\.rawValue).sorted(), forKey: .topics)
        try c.encode(done, forKey: .done)
    }
}

/// Age-band fields from `/api/me?include_age_band=true`. Decoded with snake_case conversion.
struct StarterClubAgeBand: Decodable {
    let id: Int
    let under18: Bool?
}

/// Only the athlete id and `under_18` from the athlete-scoped nutrition target.
struct StarterClubTargetAgeBand: Decodable {
    let athleteId: Int
    let under18: Bool?
}

public extension ClubAPI {
    /// Club-reported minor flag for the signed-in athlete. Returns nil unless the response
    /// names the same athlete and includes `under_18`; callers then keep the stored setup age.
    /// Some server builds ignore `include_age_band` on `/api/me`, so when that response names
    /// the same athlete without `under_18`, the athlete-scoped nutrition target is read once.
    func verifiedClubMinor(session: ClubSession) async -> Bool? {
        guard session.server == server, session.user.role == "athlete", session.user.id > 0 else { return nil }
        let athleteID = session.user.id
        let me: StarterClubAgeBand? = try? await request(
            "/api/me", token: session.token, query: [URLQueryItem(name: "include_age_band", value: "true")])
        guard let me, me.id == athleteID else { return nil }
        if let under18 = me.under18 { return under18 }
        let target: StarterClubTargetAgeBand? = try? await request(
            "/api/athletes/\(athleteID)/nutrition/target", token: session.token)
        guard let target, target.athleteId == athleteID else { return nil }
        return target.under18
    }
}
