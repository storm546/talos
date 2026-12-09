import Foundation

#if TALOS_CAMERA
import TalosMovement

/// Called only on the camera's serial queue. Video frames and landmarks stay in memory.
final class LiveFormTracker {
    enum Guide: Equatable, Sendable {
        case framing, angle, countdown(Int), tracking, cue(String)
    }

    struct Snapshot: Sendable {
        let guide: Guide
        let running: Bool
        let complete: Int
        let partial: Int
        let unclear: Int
        let holdMs: Int64
        let inBandMs: Int64
        let points: [RecordedPoseClip.Point]
        let aspect: Float
    }

    enum Update: Sendable {
        case frame(Snapshot)
        case finished(RecordedFormAnalysis)
    }

    private let core = MovementAnalysis.shared
    private let exercise: RecordedFormExercise
    private let side: String?
    private var calibration: [TalosMovement.Frame] = []
    private var readyAt: Int64?
    private var readyHip: (Float, Float)?
    private var lastCalibration: Int64?
    private var origin: Int64?
    private var outAt: Int64?
    private var stream: FormStream?
    private var aspect: Float = 0

    init(exercise: RecordedFormExercise, side: String?) {
        self.exercise = exercise
        self.side = side
    }

    var canStart: Bool { readyAt != nil && stream == nil }
    var running: Bool { stream != nil }

    func start() throws {
        guard canStart else { return }
        stream = try core.startForm(exercise: exercise.id, side: side, aspect: aspect)
        readyAt = nil
        readyHip = nil
        calibration.removeAll(keepingCapacity: true)
    }

    func receive(time: Int64, image: [RecordedPoseClip.Point], world: [RecordedPoseClip.Point], aspect: Float) throws -> Update {
        guard image.count == 33, world.count == 33 else { throw RecordedJumpError.analysisUnavailable }
        if running && aspect != self.aspect { throw RecordedJumpError.unsupportedOrientation }
        self.aspect = aspect
        if running && origin == nil { origin = time }
        let imageLandmarks = image.map(landmark)
        let frame = TalosMovement.Frame(tMs: time - (origin ?? 0), landmarks: imageLandmarks,
                                       worldLandmarks: world.map(landmark))
        let inFrame = core.formIsInFrame(frame: frame)
        if let stream {
            let progress = try core.trackForm(stream: stream, frame: frame)
            if inFrame { outAt = nil }
            else if outAt == nil { outAt = time }
            let elapsed = frame.tMs
            if (elapsed >= 5_000 && outAt.map { time - $0 >= 2_500 } == true) ||
                elapsed >= (exercise.isHold ? 300_000 : 120_000) {
                return .finished(try finish())
            }
            let guide = inFrame ? progress.cue.map(Guide.cue) ?? .tracking : .framing
            return .frame(snapshot(guide: guide, points: image, progress: progress))
        }

        let guide = try calibrate(frame, image: image, time: time, inFrame: inFrame)
        return .frame(snapshot(guide: guide, points: image))
    }

    func finish() throws -> RecordedFormAnalysis {
        guard let stream else { throw RecordedJumpError.analysisUnavailable }
        defer { self.stream = nil; origin = nil; outAt = nil }
        let json = try core.finishForm(stream: stream)
        return try RecordedFormAnalysis(metricsJSON: Data(json.utf8), source: .live)
    }

    private func calibrate(_ frame: TalosMovement.Frame, image: [RecordedPoseClip.Point],
                           time: Int64, inFrame: Bool) throws -> Guide {
        if !inFrame || lastCalibration.map({ time - $0 > 300 }) == true {
            calibration.removeAll(keepingCapacity: true)
            readyAt = nil
            readyHip = nil
        }
        lastCalibration = time
        guard inFrame else { return .framing }
        if calibration.count == 10 { calibration.removeFirst() }
        calibration.append(frame)
        guard calibration.count == 10 else { return .angle }
        let observed = core.formViewName(frames: calibration, aspect: aspect)
        guard exercise.view == "either" || observed == exercise.view else {
            readyAt = nil
            readyHip = nil
            return .angle
        }
        let hip = ((image[23].x + image[24].x) / 2, (image[23].y + image[24].y) / 2)
        if let readyHip, abs(readyHip.0 - hip.0) > 0.04 || abs(readyHip.1 - hip.1) > 0.04 {
            readyAt = nil
        }
        if readyAt == nil { readyAt = time; readyHip = hip }
        let count = 3 - Int((time - (readyAt ?? time)) / 1_000)
        if count <= 0 {
            try start()
            return .tracking
        }
        return .countdown(count)
    }

    private func snapshot(guide: Guide, points: [RecordedPoseClip.Point], progress: FormProgress? = nil) -> Snapshot {
        Snapshot(guide: guide, running: running, complete: Int(progress?.complete ?? 0),
                 partial: Int(progress?.partial ?? 0), unclear: Int(progress?.unclear ?? 0),
                 holdMs: progress?.holdMs ?? 0, inBandMs: progress?.inBandMs ?? 0, points: points, aspect: aspect)
    }

    private func landmark(_ point: RecordedPoseClip.Point) -> TalosMovement.Landmark {
        TalosMovement.Landmark(x: point.x, y: point.y, z: point.z, visibility: point.visibility)
    }
}
#endif
