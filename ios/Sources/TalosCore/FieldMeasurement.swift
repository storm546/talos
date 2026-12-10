import Foundation

public struct FieldMeasurement: Codable, Identifiable, Sendable {
    public enum Tool: String, CaseIterable, Codable, Identifiable, Sendable {
        case knee = "knee_flexion"
        case hip = "hip_flexion"
        case shoulderFlexion = "shoulder_flexion"
        case shoulderAbduction = "shoulder_abduction"
        case balance
        case sprint, agility, reaction

        public var id: String { rawValue }
        public var isTiming: Bool { [.sprint, .agility, .reaction].contains(self) }
        public var jointKey: String? { self == .balance || isTiming ? nil : rawValue }
        public var sideView: Bool { jointKey != nil && self != .shoulderAbduction }
    }

    private struct Metrics: Decodable {
        let kind: String
        let joint: String?
        let leftDeg: Double?
        let rightDeg: Double?
        let errorDeg: Double?
        let leg: String?
        let stanceMs: Int?
        let swayPct: Double?
        let swayVelocityPct: Double?
        let noiseFloorPct: Double?
        let endedBy: String?
        let warnings: [String]?
        let timeMs: Int?
        let precisionMs: Double?
        let fps: Double?
        let distanceM: Double?
        let start: String?
        let test: String?
    }

    public let id: UUID
    public let tool: Tool
    public let leftDeg: Double?
    public let rightDeg: Double?
    public let errorDeg: Double?
    public let leg: String?
    public let stanceMs: Int?
    public let swayPct: Double?
    public let swayVelocityPct: Double?
    public let noiseFloorPct: Double?
    public let endedBy: String?
    public let warnings: [String]
    public let timeMs: Int?
    public let precisionMs: Double?
    public let fps: Double?
    public let distanceM: Double?
    public let start: String?
    public let test: String?
    let body: Data

    public init(metricsJSON: Data, tool: Tool, id: UUID = UUID()) throws {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let metrics = try decoder.decode(Metrics.self, from: metricsJSON)
        guard var fields = try JSONSerialization.jsonObject(with: metricsJSON) as? [String: Any],
              metrics.kind == (tool.jointKey == nil ? tool.rawValue : "rom"), metrics.joint == tool.jointKey else {
            throw ClubError.invalidResponse
        }
        let allowed: Set<String>
        if tool.isTiming {
            guard let time = metrics.timeMs, let precision = metrics.precisionMs, let rate = metrics.fps,
                  (0...1_000).contains(precision), rate > 0, rate <= 480 else { throw ClubError.invalidResponse }
            let common: Set<String> = ["kind", "time_ms", "precision_ms", "fps"]
            switch tool {
            case .sprint:
                guard let distance = metrics.distanceM, (1...400).contains(distance), (100...120_000).contains(time),
                      let start = metrics.start, ["cue", "crossing"].contains(start) else { throw ClubError.invalidResponse }
                allowed = common.union(["distance_m", "start"])
            case .agility:
                guard (500...60_000).contains(time), let test = metrics.test, ["505", "t_test"].contains(test) else {
                    throw ClubError.invalidResponse
                }
                allowed = common.union(["test"])
            default:
                guard (50...1_500).contains(time) else { throw ClubError.invalidResponse }
                allowed = common
            }
        } else if tool == .balance {
            allowed = ["kind", "leg", "stance_ms", "sway_pct", "sway_velocity_pct", "noise_floor_pct", "ended_by", "fps", "quality"]
        } else {
            allowed = ["kind", "joint", "view", "left_deg", "right_deg", "error_deg", "quality", "warnings"]
        }
        fields = fields.filter { allowed.contains($0.key) }
        fields["client_id"] = id.uuidString.lowercased()

        self.id = id
        self.tool = tool
        leftDeg = metrics.leftDeg
        rightDeg = metrics.rightDeg
        errorDeg = metrics.errorDeg
        leg = metrics.leg
        stanceMs = metrics.stanceMs
        swayPct = metrics.swayPct
        swayVelocityPct = metrics.swayVelocityPct
        noiseFloorPct = metrics.noiseFloorPct
        endedBy = metrics.endedBy
        warnings = metrics.warnings ?? []
        timeMs = metrics.timeMs
        precisionMs = metrics.precisionMs
        fps = metrics.fps
        distanceM = metrics.distanceM
        start = metrics.start
        test = metrics.test
        body = try JSONSerialization.data(withJSONObject: fields, options: .sortedKeys)
    }
}

public extension ClubAPI {
    func saveFieldMeasurement(_ measurement: FieldMeasurement, session: ClubSession) async throws {
        struct Receipt: Decodable { let id: Int }
        guard session.server == server, session.user.role == "athlete", session.user.id > 0 else {
            throw ClubError.invalidResponse
        }
        let receipt: Receipt = try await request("/api/measurements", method: "POST",
                                                 token: session.token, body: measurement.body)
        guard receipt.id > 0 else { throw ClubError.invalidResponse }
    }
}
