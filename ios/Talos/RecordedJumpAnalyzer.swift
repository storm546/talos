import CoreMedia
import Foundation

#if TALOS_CAMERA
import AVFoundation
import CoreImage
import ImageIO
import MediaPipeTasksVision
import TalosMovement
#endif

enum RecordedJumpViewAngle: String, CaseIterable, Identifiable, Sendable {
    case auto, front, side

    var id: String { rawValue }
}

enum RecordedJumpError: Error, Equatable {
    case unavailable, noVideoTrack, invalidClip, unsupportedOrientation, unsupportedTiming, noPerson, analysisUnavailable
}

struct RecordedJumpMetrics: Decodable, Sendable {
    let test: String
    let fps: Double
    let flightTimeMs: Double?
    let jumpHeightCm: Double?
    let kneeFlexionContactL: Double?
    let kneeFlexionContactR: Double?
    let kneeFlexionPeakL: Double?
    let kneeFlexionPeakR: Double?
    let fppaPeakL: Double?
    let fppaPeakR: Double?
    let kneeAnkleRatio: Double?
    let flexionAsymmetryPct: Double?
    let quality: Double
    let warnings: [String]

    var hasFlight: Bool {
        (flightTimeMs ?? 0) > 0 && !warnings.contains("no_flight_detected")
    }
}

struct RecordedJumpAnalysis: Sendable {
    let metrics: RecordedJumpMetrics
    let metricsJSON: Data
    let duration: Double
    let truncated: Bool
    let aspect: Float
    let sampleTimes: [CMTime]
    let takeoffMs: Int64?
    let contactMs: Int64?
    let flightTimeMinMs: Int64?
    let flightTimeMaxMs: Int64?
    let suggestedTakeoffMs: Int64?
    let suggestedLandingMs: Int64?
    fileprivate let clip: RecordedPoseClip
    fileprivate let view: RecordedJumpViewAngle

    var timestampsMs: [Int64] { clip.frames.map(\.milliseconds) }
}

fileprivate struct RecordedPoseClip: Sendable {
    struct Point: Sendable {
        let x: Float
        let y: Float
        let z: Float
        let visibility: Float
    }

    struct PoseFrame: Sendable {
        let time: CMTime
        let milliseconds: Int64
        let image: [Point]
        let world: [Point]
    }

    let duration: Double
    let aspect: Float
    let frames: [PoseFrame]
}

enum RecordedJumpAnalyzer {
    static var isAvailable: Bool {
        #if TALOS_CAMERA
        Bundle.main.url(forResource: "pose_landmarker_heavy", withExtension: "task") != nil
        #else
        false
        #endif
    }

    static func analyze(url: URL, test: String, view: RecordedJumpViewAngle = .auto,
                        progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws -> RecordedJumpAnalysis {
        #if TALOS_CAMERA
        try Task.checkCancellation()
        guard test == "cmj" || test == "drop_jump", url.isFileURL else { throw RecordedJumpError.invalidClip }
        guard let model = Bundle.main.path(forResource: "pose_landmarker_heavy", ofType: "task") else {
            throw RecordedJumpError.unavailable
        }
        let work = Task.detached(priority: .userInitiated) {
            let clip = try await readClip(url, model: model, progress: progress)
            let result = try measure(clip, test: test, view: view)
            progress(1)
            return result
        }
        return try await awaitWork(work)
        #else
        throw RecordedJumpError.unavailable
        #endif
    }

    static func review(_ recorded: RecordedJumpAnalysis, takeoffMs: Int64,
                       landingMs: Int64) async throws -> RecordedJumpAnalysis {
        #if TALOS_CAMERA
        try Task.checkCancellation()
        let work = Task.detached(priority: .userInitiated) {
            try measure(recorded.clip, test: recorded.metrics.test, view: recorded.view,
                        edges: (takeoffMs, landingMs))
        }
        return try await awaitWork(work)
        #else
        throw RecordedJumpError.unavailable
        #endif
    }
}

#if TALOS_CAMERA
private extension RecordedJumpAnalyzer {
    static var clipLimit: Double { 10 }
    static var landmarkCount: Int { 33 }
    typealias Point = RecordedPoseClip.Point
    typealias PoseFrame = RecordedPoseClip.PoseFrame

    static func awaitWork<Value: Sendable>(_ task: Task<Value, Error>) async throws -> Value {
        try await withTaskCancellationHandler {
            let result = try await task.value
            try Task.checkCancellation()
            return result
        } onCancel: {
            task.cancel()
        }
    }

    static func readClip(_ url: URL, model: String, progress: @Sendable (Double) -> Void) async throws -> RecordedPoseClip {
        let asset = AVURLAsset(url: url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
        let duration: CMTime
        let track: AVAssetTrack
        let transform: CGAffineTransform
        let segments: [AVAssetTrackSegment]
        do {
            duration = try await asset.load(.duration)
            guard let video = try await asset.loadTracks(withMediaType: .video).first else {
                throw RecordedJumpError.noVideoTrack
            }
            track = video
            transform = try await track.load(.preferredTransform)
            segments = try await track.load(.segments)
        } catch {
            try Task.checkCancellation()
            throw (error as? RecordedJumpError) ?? .invalidClip
        }
        try Task.checkCancellation()

        let seconds = duration.seconds
        guard duration.isNumeric, seconds.isFinite, seconds > 0 else { throw RecordedJumpError.invalidClip }
        // An edit that changes the time scale changes the measured duration of every motion in that segment.
        let retimed = segments.contains { segment in
            guard !segment.isEmpty else { return false }
            let source = segment.timeMapping.source.duration.seconds
            let target = segment.timeMapping.target.duration.seconds
            return source.isFinite && target.isFinite && source > 0 && target > 0 && abs(source - target) > 0.03 * target
        }
        guard !retimed else { throw RecordedJumpError.unsupportedTiming }
        let displayOrientation = try imageOrientation(transform)
        let limit = min(seconds, clipLimit)
        let limitTime = CMTime(seconds: limit, preferredTimescale: 1_000_000_000)

        let options = PoseLandmarkerOptions()
        options.baseOptions.modelAssetPath = model
        // MediaPipe defaults to CPU, the same delegate as the Android recorded pipeline.
        options.runningMode = .video
        options.numPoses = 1
        options.minPoseDetectionConfidence = 0.5
        options.minPosePresenceConfidence = 0.5
        options.minTrackingConfidence = 0.5
        let landmarker: PoseLandmarker
        do {
            landmarker = try PoseLandmarker(options: options)
        } catch {
            throw RecordedJumpError.analysisUnavailable
        }

        let reader: AVAssetReader
        do {
            reader = try AVAssetReader(asset: asset)
        } catch {
            throw RecordedJumpError.invalidClip
        }
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
        ])
        output.alwaysCopiesSampleData = false
        reader.timeRange = CMTimeRange(start: .zero, duration: limitTime)
        guard reader.canAdd(output) else { throw RecordedJumpError.invalidClip }
        reader.add(output)
        guard reader.startReading() else { throw RecordedJumpError.invalidClip }
        defer {
            if reader.status == .reading { reader.cancelReading() }
        }

        let context = CIContext(options: [.cacheIntermediates: false])
        let absent = Array(repeating: Point(x: 0, y: 0, z: 0, visibility: 0), count: landmarkCount)
        var converter: OrientedPoseImage?
        var frames: [PoseFrame] = []
        var foundPerson = false
        var lastReported = -1.0

        while true {
            try Task.checkCancellation()
            guard let sample = output.copyNextSampleBuffer() else { break }
            let time = CMSampleBufferGetPresentationTimeStamp(sample)
            guard time.isNumeric else { throw RecordedJumpError.unsupportedTiming }
            if time >= limitTime { continue }
            guard time >= .zero,
                  let pixels = CMSampleBufferGetImageBuffer(sample) else { throw RecordedJumpError.invalidClip }
            let milliseconds = CMTimeConvertScale(time, timescale: 1_000, method: .roundTowardZero).value
            if let last = frames.last, milliseconds <= last.milliseconds {
                throw RecordedJumpError.unsupportedTiming
            }

            try autoreleasepool {
                if converter == nil {
                    converter = try OrientedPoseImage(source: pixels, orientation: displayOrientation, context: context)
                }
                guard let converter else { throw RecordedJumpError.invalidClip }
                let image = try converter.convert(pixels)
                let result: PoseLandmarkerResult
                do {
                    result = try landmarker.detect(videoFrame: MPImage(pixelBuffer: image),
                                                   timestampInMilliseconds: Int(milliseconds))
                } catch {
                    throw RecordedJumpError.analysisUnavailable
                }
                let pose = result.landmarks.first
                let world = result.worldLandmarks.first
                if let pose, let world, pose.count == landmarkCount, world.count == landmarkCount {
                    let points = pose.map { Point(x: $0.x, y: $0.y, z: $0.z, visibility: $0.visibility?.floatValue ?? 0) }
                    let worldPoints = world.map {
                        Point(x: $0.x, y: $0.y, z: $0.z, visibility: $0.visibility?.floatValue ?? 0)
                    }
                    frames.append(PoseFrame(time: time, milliseconds: milliseconds, image: points, world: worldPoints))
                    foundPerson = true
                } else {
                    frames.append(PoseFrame(time: time, milliseconds: milliseconds, image: absent, world: absent))
                }
            }

            let progressValue = min(time.seconds / limit, 0.99)
            if progressValue - lastReported >= 0.02 {
                lastReported = progressValue
                progress(progressValue)
            }
        }
        try Task.checkCancellation()
        guard reader.status != .failed, reader.status != .cancelled, let first = frames.first, let last = frames.last,
              let converter else { throw RecordedJumpError.invalidClip }
        let exactFPS = Double(frames.count - 1) / (last.time - first.time).seconds
        guard frames.count >= 2, (10...480).contains(exactFPS) else { throw RecordedJumpError.unsupportedTiming }
        guard foundPerson else { throw RecordedJumpError.noPerson }
        return RecordedPoseClip(duration: seconds, aspect: converter.aspect, frames: frames)
    }

    static func imageOrientation(_ transform: CGAffineTransform) throws -> CGImagePropertyOrientation {
        // AVFoundation's display matrix uses a downward screen axis. CIImage applies the equivalent EXIF orientation.
        let candidates: [(CGFloat, CGFloat, CGFloat, CGFloat, CGImagePropertyOrientation)] = [
            (1, 0, 0, 1, .up), (0, 1, -1, 0, .right), (-1, 0, 0, -1, .down), (0, -1, 1, 0, .left)
        ]
        for (a, b, c, d, orientation) in candidates
        where abs(a - transform.a) < 0.001 && abs(b - transform.b) < 0.001 &&
            abs(c - transform.c) < 0.001 && abs(d - transform.d) < 0.001 {
            return orientation
        }
        // A mirrored or non-orthogonal track would invalidate the anatomical side or measurement geometry.
        throw RecordedJumpError.unsupportedOrientation
    }

    static func measure(_ clip: RecordedPoseClip, test: String, view: RecordedJumpViewAngle,
                        edges: (Int64, Int64)? = nil) throws -> RecordedJumpAnalysis {
        try Task.checkCancellation()
        func landmark(_ point: Point) -> TalosMovement.Landmark {
            TalosMovement.Landmark(x: point.x, y: point.y, z: point.z, visibility: point.visibility)
        }

        let frames = try clip.frames.map { pose in
            try Task.checkCancellation()
            return TalosMovement.Frame(tMs: pose.milliseconds, landmarks: pose.image.map(landmark),
                                       worldLandmarks: pose.world.map(landmark))
        }
        let core = MovementAnalysis.shared
        do {
            let analysis = if let (takeoff, landing) = edges {
                try core.reviewJump(frames: frames, test: test, aspect: clip.aspect,
                                    view: coreView(view, auto: .auto, front: .front, side: .side),
                                    takeoffMs: takeoff, landingMs: landing)
            } else {
                try core.jump(frames: frames, test: test, aspect: clip.aspect,
                              view: coreView(view, auto: .auto, front: .front, side: .side))
            }
            let data = Data(try core.jumpJson(analysis: analysis).utf8)
            let decoder = JSONDecoder()
            decoder.keyDecodingStrategy = .convertFromSnakeCase
            let metrics = try decoder.decode(RecordedJumpMetrics.self, from: data)
            try Task.checkCancellation()
            return RecordedJumpAnalysis(metrics: metrics, metricsJSON: data, duration: clip.duration,
                                        truncated: clip.duration > clipLimit, aspect: clip.aspect,
                                        sampleTimes: clip.frames.map(\.time),
                                        takeoffMs: analysis.takeoffMs?.int64Value, contactMs: analysis.contactMs?.int64Value,
                                        flightTimeMinMs: analysis.flightTimeMinMs?.int64Value,
                                        flightTimeMaxMs: analysis.flightTimeMaxMs?.int64Value,
                                        suggestedTakeoffMs: analysis.learnedSuggestion?.takeoffMs,
                                        suggestedLandingMs: analysis.learnedSuggestion?.landingMs, clip: clip, view: view)
        } catch {
            try Task.checkCancellation()
            throw RecordedJumpError.analysisUnavailable
        }
    }

    static func coreView<Value>(_ view: RecordedJumpViewAngle, auto: Value, front: Value, side: Value) -> Value {
        switch view {
        case .auto: auto
        case .front: front
        case .side: side
        }
    }
}

private struct OrientedPoseImage {
    let aspect: Float
    private let orientation: CGImagePropertyOrientation
    private let context: CIContext
    private let sourceWidth: Int
    private let sourceHeight: Int
    private let pool: CVPixelBufferPool
    private let width: Int
    private let height: Int

    init(source: CVPixelBuffer, orientation: CGImagePropertyOrientation, context: CIContext) throws {
        self.orientation = orientation
        self.context = context
        sourceWidth = CVPixelBufferGetWidth(source)
        sourceHeight = CVPixelBufferGetHeight(source)
        guard sourceWidth > 0, sourceHeight > 0 else { throw RecordedJumpError.invalidClip }
        let swapsAxes = orientation == .left || orientation == .right
        let orientedWidth = swapsAxes ? sourceHeight : sourceWidth
        let orientedHeight = swapsAxes ? sourceWidth : sourceHeight
        aspect = Float(orientedWidth) / Float(orientedHeight)
        let scale = min(1, 720.0 / Double(max(orientedWidth, orientedHeight)))
        width = max(1, Int((Double(orientedWidth) * scale).rounded()))
        height = max(1, Int((Double(orientedHeight) * scale).rounded()))
        let attributes: [String: Any] = [
            kCVPixelBufferWidthKey as String: width,
            kCVPixelBufferHeightKey as String: height,
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferIOSurfacePropertiesKey as String: [:] as [String: Any]
        ]
        var pool: CVPixelBufferPool?
        guard CVPixelBufferPoolCreate(kCFAllocatorDefault, nil, attributes as CFDictionary, &pool) == kCVReturnSuccess,
              let pool else { throw RecordedJumpError.analysisUnavailable }
        self.pool = pool
    }

    func convert(_ pixels: CVPixelBuffer) throws -> CVPixelBuffer {
        guard CVPixelBufferGetWidth(pixels) == sourceWidth, CVPixelBufferGetHeight(pixels) == sourceHeight,
              CVPixelBufferGetPixelFormatType(pixels) == kCVPixelFormatType_32BGRA else {
            throw RecordedJumpError.unsupportedOrientation
        }
        if orientation == .up && sourceWidth == width && sourceHeight == height {
            return pixels
        }
        var target: CVPixelBuffer?
        guard CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &target) == kCVReturnSuccess,
              let target else { throw RecordedJumpError.analysisUnavailable }
        let frame = CIImage(cvPixelBuffer: pixels).oriented(orientation)
        let origin = frame.extent.origin
        let horizontalScale = CGFloat(width) / frame.extent.width
        let verticalScale = CGFloat(height) / frame.extent.height
        let image = frame.transformed(by: CGAffineTransform(translationX: -origin.x, y: -origin.y))
            .transformed(by: CGAffineTransform(scaleX: horizontalScale, y: verticalScale))
        context.render(image, to: target, bounds: CGRect(x: 0, y: 0, width: CGFloat(width), height: CGFloat(height)),
                       colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
        return target
    }
}
#endif
