import Foundation

public struct PhoneDiagnosticTrial: Hashable, Identifiable, Sendable {
    public let id: Int
    public var isJump: Bool { id <= 20 }
    public var direction: String? { isJump ? ((id - 1) % 10 < 5 ? "front" : "side") : nil }
    public var plannedRate: Int? { isJump ? (id <= 10 ? 30 : 60) : nil }

    public static let all = (1...23).map(PhoneDiagnosticTrial.init(id:))
}

public struct PhoneDiagnosticRun: Codable, Identifiable, Sendable {
    public enum Kind: String, Codable, Sendable { case jump, recordedSquat, liveSquat }
    public enum Outcome: String, Codable, Sendable { case measured, noFlight, failed, cancelled }

    public struct Latency: Codable, Sendable {
        public let count: Int
        public let mean: Double
        public let p95: Double

        public init?(_ samples: [Double]) {
            guard !samples.isEmpty, samples.allSatisfy({ $0.isFinite && $0 >= 0 }) else { return nil }
            count = samples.count
            mean = samples.reduce(0, +) / Double(count)
            p95 = samples.sorted()[Int(ceil(Double(count) * 0.95)) - 1]
        }
    }

    public let id: UUID
    public let trial: Int
    public let kind: Kind
    public let outcome: Outcome
    public let direction: String?
    public let plannedRate: Int?
    public let targetRate: Int?
    public let observedRate: Double?
    public let quality: Double?
    public let clipMilliseconds: Double?
    public let elapsedMilliseconds: Double
    public let decode: Latency?
    public let pose: Latency?
    public let skippedFrames: Int?
    public let batteryStartPercent: Double?
    public let batteryEndPercent: Double?
    public let thermal: String
    public let platform: String
    public let model: String
    public let appReps: Int?
    public var humanReps: Int?

    public init(trial: PhoneDiagnosticTrial, kind: Kind, outcome: Outcome, targetRate: Int? = nil,
                observedRate: Double? = nil, quality: Double? = nil, clipMilliseconds: Double? = nil,
                elapsedMilliseconds: Double, decode: Latency? = nil, pose: Latency? = nil, skippedFrames: Int? = nil,
                batteryStartPercent: Double? = nil, batteryEndPercent: Double? = nil,
                thermal: String, platform: String, model: String, appReps: Int? = nil) {
        id = UUID()
        self.trial = trial.id
        self.kind = kind
        self.outcome = outcome
        direction = trial.direction
        plannedRate = trial.plannedRate
        self.targetRate = targetRate
        self.observedRate = observedRate
        self.quality = quality
        self.clipMilliseconds = clipMilliseconds
        self.elapsedMilliseconds = elapsedMilliseconds
        self.decode = decode
        self.pose = pose
        self.skippedFrames = skippedFrames
        self.batteryStartPercent = batteryStartPercent
        self.batteryEndPercent = batteryEndPercent
        self.thermal = thermal
        self.platform = platform
        self.model = model
        self.appReps = appReps
    }

    public var completesTrial: Bool {
        if kind == .jump {
            guard (1...20).contains(trial), outcome == .measured || outcome == .noFlight,
                  let targetRate, let observedRate else { return false }
            return abs(Double(targetRate) - observedRate) <= 5
        }
        return (21...23).contains(trial) && outcome == .measured && appReps != nil && humanReps != nil
    }

    public static func csv(_ runs: [Self]) -> String {
        let header = "trial,kind,status,platform,model,thermal,view,planned_fps,target_fps,observed_fps,quality,clip_ms,wall_ms,decoded_frames,decode_mean_ms,decode_p95_ms,analysed_frames,pose_mean_ms,pose_p95_ms,skipped_frames,app_reps,human_reps,battery_start_pct,battery_end_pct"
        let rows = runs.map { run in
            let values = [
                String(run.trial), run.kind.rawValue, run.outcome.rawValue, cell(run.platform), cell(run.model),
                cell(run.thermal), run.direction ?? "", integer(run.plannedRate), integer(run.targetRate),
                number(run.observedRate), number(run.quality), number(run.clipMilliseconds),
                number(run.elapsedMilliseconds), integer(run.decode?.count), number(run.decode?.mean),
                number(run.decode?.p95), integer(run.pose?.count), number(run.pose?.mean), number(run.pose?.p95),
                integer(run.skippedFrames), integer(run.appReps), integer(run.humanReps),
                number(run.batteryStartPercent), number(run.batteryEndPercent)
            ]
            return values.joined(separator: ",")
        }
        return ([header] + rows).joined(separator: "\r\n") + "\r\n"
    }

    private static func cell(_ raw: String) -> String {
        let initial = raw.trimmingCharacters(in: .whitespacesAndNewlines).first
        let prefix = initial.map { "=+-@".contains($0) } == true ? "'" : ""
        return "\"" + prefix + raw.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    private static func integer(_ value: Int?) -> String { value.map(String.init) ?? "" }

    private static func number(_ value: Double?) -> String {
        value.map { String(format: "%.3f", locale: Locale(identifier: "en_US_POSIX"), $0) } ?? ""
    }
}
