import Foundation
import TalosCore
#if TALOS_CAMERA
import TalosMovement
#endif

enum RecordedFormError: Error, Equatable {
    case clipTooLong, unsupportedSelection
}

struct RecordedFormExercise: Identifiable, Sendable {
    struct Check: Identifiable, Sendable {
        let id: String
        let labelEn: String
        let labelBg: String
        let unit: String
        let cueEn: String
        let cueBg: String
    }

    let id: String
    let nameEn: String
    let nameBg: String
    let setupEn: String
    let setupBg: String
    let reasonEn: String?
    let reasonBg: String?
    let experimental: Bool
    let sided: Bool
    let view: String
    let mode: String
    let catalogue: [String]
    let checks: [Check]

    var isHold: Bool { mode == "hold" }

    func name(bulgarian: Bool) -> String { bulgarian ? nameBg : nameEn }

    func matches(_ query: String) -> Bool {
        query.isEmpty || ([nameEn, nameBg] + catalogue).contains { $0.localizedCaseInsensitiveContains(query) }
    }
}

struct RecordedFormResult: Decodable, Sendable {
    let exercise: String
    let side: String?
    let view: String
    let fps: Double
    let quality: Double
    let summary: FormHistoryEntry.Summary
    let repetitions: [FormHistoryEntry.Repetition]
    let warnings: [String]
}

struct RecordedFormAnalysis: Sendable {
    enum Source: String, Sendable { case video, live }

    let result: RecordedFormResult
    let clientID: UUID
    let source: Source
    private let metricsJSON: Data

    init(metricsJSON: Data, clientID: UUID = UUID(), source: Source = .video) throws {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        result = try decoder.decode(RecordedFormResult.self, from: metricsJSON)
        self.clientID = clientID
        self.source = source
        self.metricsJSON = metricsJSON
    }

    func uploadBody() throws -> Data {
        guard result.repetitions.count <= 100,
              var metrics = try JSONSerialization.jsonObject(with: metricsJSON) as? [String: Any] else {
            throw ClubError.invalidResponse
        }
        metrics["client_id"] = clientID.uuidString.lowercased()
        metrics["source"] = source.rawValue
        if source == .video { metrics.removeValue(forKey: "mode") }
        return try JSONSerialization.data(withJSONObject: metrics, options: [.sortedKeys])
    }
}

enum RecordedFormAnalyzer {
    static var catalogue: [RecordedFormExercise] {
        #if TALOS_CAMERA
        FormExercises.shared.all.map { exercise in
            RecordedFormExercise(id: exercise.id, nameEn: exercise.nameEn, nameBg: exercise.nameBg,
                                 setupEn: exercise.setupEn, setupBg: exercise.setupBg,
                                 reasonEn: exercise.reasonEn, reasonBg: exercise.reasonBg,
                                 experimental: exercise.experimental, sided: exercise.sided,
                                 view: exercise.signalFront == nil ? exercise.view : "either", mode: exercise.mode,
                                 catalogue: exercise.catalogue, checks: exercise.checks.map { check in
                RecordedFormExercise.Check(id: check.key, labelEn: check.labelEn, labelBg: check.labelBg,
                                           unit: check.unit, cueEn: check.cueEn, cueBg: check.cueBg)
            })
        }
        #else
        []
        #endif
    }

    static func analyze(url: URL, exercise: RecordedFormExercise, side: String?,
                        progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws -> RecordedFormAnalysis {
        #if TALOS_CAMERA
        try Task.checkCancellation()
        guard url.isFileURL else { throw RecordedJumpError.invalidClip }
        guard exercise.sided ? (side == "L" || side == "R") : side == nil else {
            throw RecordedFormError.unsupportedSelection
        }
        guard let model = RecordedPoseVideo.modelPath else { throw RecordedJumpError.unavailable }

        let work = Task.detached(priority: .userInitiated) {
            let clip = try await RecordedPoseVideo.readClip(url, model: model, purpose: .form, progress: progress)
            let result = try measure(clip, exercise: exercise, side: side)
            progress(1)
            return result
        }
        return try await RecordedPoseVideo.awaitWork(work)
        #else
        throw RecordedJumpError.unavailable
        #endif
    }

    #if TALOS_CAMERA
    static func measure(_ clip: RecordedPoseClip, exercise: RecordedFormExercise, side: String?) throws -> RecordedFormAnalysis {
        let frames = try clip.movementFrames()
        let core = MovementAnalysis.shared
        do {
            let view = try core.cameraView(name: "auto")
            let form = try core.form(frames: frames, exercise: exercise.id, side: side, aspect: clip.aspect, view: view)
            let result = try RecordedFormAnalysis(metricsJSON: Data(core.formJson(metrics: form).utf8))
            try Task.checkCancellation()
            return result
        } catch {
            try Task.checkCancellation()
            RecordedPoseVideo.diagnostic(error, stage: "analyze shared exercise form")
            throw RecordedJumpError.analysisUnavailable
        }
    }
    #endif
}
