import Foundation

public struct FieldMeasurement: Codable, Identifiable, Sendable {
    public enum Tool: String, CaseIterable, Codable, Identifiable, Sendable {
        case knee = "knee_flexion"
        case hip = "hip_flexion"
        case shoulderFlexion = "shoulder_flexion"
        case shoulderAbduction = "shoulder_abduction"
        case balance

        public var id: String { rawValue }
        public var jointKey: String? { self == .balance ? nil : rawValue }
        public var sideView: Bool { self != .balance && self != .shoulderAbduction }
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
    let body: Data

    public init(metricsJSON: Data, tool: Tool, id: UUID = UUID()) throws {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let metrics = try decoder.decode(Metrics.self, from: metricsJSON)
        guard var fields = try JSONSerialization.jsonObject(with: metricsJSON) as? [String: Any],
              metrics.kind == (tool == .balance ? "balance" : "rom"), metrics.joint == tool.jointKey else {
            throw ClubError.invalidResponse
        }
        let allowed: Set<String> = tool == .balance
            ? ["kind", "leg", "stance_ms", "sway_pct", "sway_velocity_pct", "noise_floor_pct", "ended_by", "fps", "quality"]
            : ["kind", "joint", "view", "left_deg", "right_deg", "error_deg", "quality", "warnings"]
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
