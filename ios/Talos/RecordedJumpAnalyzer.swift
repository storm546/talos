import CoreMedia
import Foundation

#if TALOS_CAMERA
import AVFoundation
import CoreImage
import ImageIO
import MediaPipeTasksVision
import OSLog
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

struct RecordedPoseClip: Sendable {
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

    #if TALOS_CAMERA
    func movementFrames() throws -> [TalosMovement.Frame] {
        func landmark(_ point: Point) -> TalosMovement.Landmark {
            TalosMovement.Landmark(x: point.x, y: point.y, z: point.z, visibility: point.visibility)
        }

        return try frames.map { pose in
            try Task.checkCancellation()
            return TalosMovement.Frame(tMs: pose.milliseconds, landmarks: pose.image.map(landmark),
                                       worldLandmarks: pose.world.map(landmark))
        }
    }
    #endif
}

enum RecordedJumpAnalyzer {
    static var isAvailable: Bool {
        #if TALOS_CAMERA
        RecordedPoseVideo.modelPath != nil
        #else
        false
        #endif
    }

    static func analyze(url: URL, test: String, view: RecordedJumpViewAngle = .auto, diagnostics: DiagnosticTiming? = nil,
                        progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws -> RecordedJumpAnalysis {
        #if TALOS_CAMERA
        try Task.checkCancellation()
        guard test == "cmj" || test == "drop_jump", url.isFileURL else { throw RecordedJumpError.invalidClip }
        guard let model = RecordedPoseVideo.modelPath else {
            throw RecordedJumpError.unavailable
        }
        let work = Task.detached(priority: .userInitiated) {
            let clip = try await RecordedPoseVideo.readClip(url, model: model, purpose: .jump, diagnostics: diagnostics,
                                                           progress: progress)
            let result = try measure(clip, test: test, view: view)
            progress(1)
            return result
        }
        return try await RecordedPoseVideo.awaitWork(work)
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
        return try await RecordedPoseVideo.awaitWork(work)
        #else
        throw RecordedJumpError.unavailable
        #endif
    }
}

#if TALOS_CAMERA
enum RecordedPoseVideo {
    enum Purpose {
        case jump, form

        var clipLimit: Double { self == .jump ? 10 : 60 }
    }

    static var modelPath: String? { Bundle.main.path(forResource: "pose_landmarker_heavy", ofType: "task") }
    private static let landmarkCount = 33
    private typealias Point = RecordedPoseClip.Point
    private typealias PoseFrame = RecordedPoseClip.PoseFrame

    static func awaitWork<Value: Sendable>(_ task: Task<Value, Error>) async throws -> Value {
        try await withTaskCancellationHandler {
            let result = try await task.value
            try Task.checkCancellation()
            return result
        } onCancel: {
            task.cancel()
        }
    }

    static func readClip(_ url: URL, model: String, purpose: Purpose, diagnostics: DiagnosticTiming? = nil,
                         progress: @Sendable (Double) -> Void) async throws -> RecordedPoseClip {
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
        diagnostics?.recordClipDuration(seconds)
        if purpose == .form && seconds > purpose.clipLimit { throw RecordedFormError.clipTooLong }
        // An edit that changes the time scale changes the measured duration of every motion in that segment.
        let retimed = segments.contains { segment in
            guard !segment.isEmpty else { return false }
            let source = segment.timeMapping.source.duration.seconds
            let target = segment.timeMapping.target.duration.seconds
            return source.isFinite && target.isFinite && source > 0 && target > 0 && abs(source - target) > 0.03 * target
        }
        guard !retimed else { throw RecordedJumpError.unsupportedTiming }
        let displayOrientation = try imageOrientation(transform)
        let limit = min(seconds, purpose.clipLimit)
        let limitTime = CMTime(seconds: limit, preferredTimescale: 1_000_000_000)
        if let captureRate = try await androidCaptureRate(asset, url: url) {
            let playbackRate = try sampleRate(asset: asset, track: track, limit: limitTime)
            guard abs(captureRate - playbackRate) <= 0.03 * playbackRate else {
                throw RecordedJumpError.unsupportedTiming
            }
        }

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
            diagnostic(error, stage: "create MediaPipe pose landmarker")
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
        var foundPose = false
        var visibleLeftLeg = 0
        var visibleRightLeg = 0
        var lastReported = -1.0

        while true {
            try Task.checkCancellation()
            let decodeStart = diagnostics.map { _ in DispatchTime.now() }
            guard let sample = output.copyNextSampleBuffer() else { break }
            if let decodeStart { diagnostics?.recordDecode(since: decodeStart) }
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
                let input: MPImage
                do {
                    input = try MPImage(pixelBuffer: image)
                } catch {
                    diagnostic(error, stage: "bridge decoded frame", frame: frames.count)
                    throw RecordedJumpError.analysisUnavailable
                }
                let result: PoseLandmarkerResult
                let poseStart = diagnostics.map { _ in DispatchTime.now() }
                do {
                    result = try landmarker.detect(videoFrame: input, timestampInMilliseconds: Int(milliseconds))
                    if let poseStart { diagnostics?.recordPose(since: poseStart) }
                } catch {
                    diagnostic(error, stage: "detect video pose", frame: frames.count)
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
                    foundPose = true
                    if purpose == .jump {
                        if hasVisibleLeg(points, hip: 23) { visibleLeftLeg += 1 }
                        if hasVisibleLeg(points, hip: 24) { visibleRightLeg += 1 }
                    }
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
        // The shared core requires ten angle frames with an observed hip, knee and ankle. A lone
        // detector hit on a background pattern cannot meet that minimum even in a one-leg side view.
        if purpose == .jump && max(visibleLeftLeg, visibleRightLeg) < 10 {
            #if DEBUG && targetEnvironment(simulator)
            Logger(subsystem: "cloud.stormlabs.talos", category: "jump").debug(
                "Insufficient tracked frames: left \(visibleLeftLeg), right \(visibleRightLeg), total \(frames.count)"
            )
            #endif
            throw RecordedJumpError.noPerson
        }
        guard foundPose else { throw RecordedJumpError.noPerson }
        return RecordedPoseClip(duration: seconds, aspect: converter.aspect, frames: frames)
    }

    private static func hasVisibleLeg(_ points: [Point], hip: Int) -> Bool {
        [hip, hip + 2, hip + 4].allSatisfy { points[$0].visibility >= 0.5 }
    }

    static func diagnostic(_ error: Error, stage: String, frame: Int? = nil) {
        #if DEBUG && targetEnvironment(simulator)
        let underlying = error as NSError
        let location = frame.map { " at frame \($0)" } ?? ""
        Logger(subsystem: "cloud.stormlabs.talos", category: "jump").error(
            "\(stage, privacy: .public)\(location, privacy: .public): \(underlying.domain, privacy: .public) \(underlying.code), \(underlying.localizedDescription, privacy: .public)"
        )
        #endif
    }

    private static func androidCaptureRate(_ asset: AVURLAsset, url: URL) async throws -> Double? {
        let key = "com.android.capture.fps"
        let metadata = try? await asset.loadMetadata(for: .quickTimeMetadata)
        try Task.checkCancellation()
        for item in metadata ?? [] where item.key as? String == key || item.identifier?.rawValue == "mdta/" + key {
            let numeric = (try? await item.load(.numberValue))?.doubleValue
            let string = try? await item.load(.stringValue)
            if let value = numeric ?? string.flatMap({ Double($0) }), value.isFinite && value > 0 {
                return value
            }
        }
        // Some Android MP4s put the IEEE-754 value in moov/meta without exposing it through AVFoundation metadata.
        return AndroidCaptureMetadata.read(url, key: key)
    }

    private static func sampleRate(asset: AVAsset, track: AVAssetTrack, limit: CMTime) throws -> Double {
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: nil)
        output.alwaysCopiesSampleData = false
        reader.timeRange = CMTimeRange(start: .zero, duration: limit)
        guard reader.canAdd(output) else { throw RecordedJumpError.invalidClip }
        reader.add(output)
        guard reader.startReading() else { throw RecordedJumpError.invalidClip }
        defer {
            if reader.status == .reading { reader.cancelReading() }
        }

        // Compressed frames may arrive in decode order. Use the actual presentation span, including all samples.
        var times = Set<CMTime>()
        var first = limit
        var last = CMTime.zero
        while let sample = output.copyNextSampleBuffer() {
            try Task.checkCancellation()
            let time = CMSampleBufferGetPresentationTimeStamp(sample)
            guard time.isNumeric else { throw RecordedJumpError.unsupportedTiming }
            if time >= .zero && time < limit && times.insert(time).inserted {
                first = min(first, time)
                last = max(last, time)
            }
        }
        try Task.checkCancellation()
        let rate = Double(times.count - 1) / (last - first).seconds
        guard reader.status != .failed, reader.status != .cancelled, times.count >= 2, (10...480).contains(rate) else {
            throw RecordedJumpError.unsupportedTiming
        }
        return rate
    }

    private static func imageOrientation(_ transform: CGAffineTransform) throws -> CGImagePropertyOrientation {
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
}

private extension RecordedJumpAnalyzer {
    static func measure(_ clip: RecordedPoseClip, test: String, view: RecordedJumpViewAngle,
                        edges: (Int64, Int64)? = nil) throws -> RecordedJumpAnalysis {
        try Task.checkCancellation()
        let frames = try clip.movementFrames()
        let core = MovementAnalysis.shared
        var stage = "resolve camera view"
        do {
            let cameraView = try core.cameraView(name: view.rawValue)
            stage = edges == nil ? "analyze shared movement frames" : "review shared movement frames"
            let analysis = if let (takeoff, landing) = edges {
                try core.reviewJump(frames: frames, test: test, aspect: clip.aspect,
                                    view: cameraView,
                                    takeoffMs: takeoff, landingMs: landing)
            } else {
                try core.jump(frames: frames, test: test, aspect: clip.aspect,
                              view: cameraView)
            }
            stage = "decode shared movement metrics"
            let data = Data(try core.jumpJson(analysis: analysis).utf8)
            let decoder = JSONDecoder()
            decoder.keyDecodingStrategy = .convertFromSnakeCase
            let metrics = try decoder.decode(RecordedJumpMetrics.self, from: data)
            try Task.checkCancellation()
            return RecordedJumpAnalysis(metrics: metrics, metricsJSON: data, duration: clip.duration,
                                        truncated: clip.duration > RecordedPoseVideo.Purpose.jump.clipLimit, aspect: clip.aspect,
                                        sampleTimes: clip.frames.map(\.time),
                                        takeoffMs: analysis.takeoffMs?.int64Value, contactMs: analysis.contactMs?.int64Value,
                                        flightTimeMinMs: analysis.flightTimeMinMs?.int64Value,
                                        flightTimeMaxMs: analysis.flightTimeMaxMs?.int64Value,
                                        suggestedTakeoffMs: analysis.learnedSuggestion?.takeoffMs,
                                        suggestedLandingMs: analysis.learnedSuggestion?.landingMs, clip: clip, view: view)
        } catch {
            try Task.checkCancellation()
            RecordedPoseVideo.diagnostic(error, stage: stage)
            throw RecordedJumpError.analysisUnavailable
        }
    }
}

/// Reads the Android float metadata even when AVFoundation doesn't recognize its QuickTime key.
private enum AndroidCaptureMetadata {
    static func read(_ url: URL, key: String) -> Double? {
        guard let file = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? file.close() }
        guard let length = try? file.seekToEnd(), let moov = box("moov", in: 0..<length, file: file),
              let meta = box("meta", in: moov, file: file), meta.count >= 4
        else { return nil }
        let children = (meta.lowerBound + 4)..<meta.upperBound
        guard let keys = box("keys", in: children, file: file), keys.count >= 8,
              let count = read32(at: keys.lowerBound + 4, file: file), count <= 4096,
              let items = box("ilst", in: children, file: file)
        else { return nil }
        var offset = keys.lowerBound + 8
        for index in 0..<count {
            guard offset + 8 <= keys.upperBound, let size = read32(at: offset, file: file), size >= 8,
                  UInt64(size) <= keys.upperBound - offset
            else { return nil }
            if Int(size) == key.utf8.count + 8,
               let name = bytes(Int(size) - 4, at: offset + 4, file: file),
               name == Data(("mdta" + key).utf8),
               let item = box(index + 1, in: items, file: file),
               let value = box("data", in: item, file: file), value.count >= 12,
               read32(at: value.lowerBound, file: file) == 23,
               let bits = read32(at: value.lowerBound + 8, file: file) {
                let rate = Double(Float(bitPattern: bits))
                return rate.isFinite && rate > 0 ? rate : nil
            }
            offset += UInt64(size)
        }
        return nil
    }

    private static func box(_ type: String, in bounds: Range<UInt64>, file: FileHandle) -> Range<UInt64>? {
        let code = type.utf8.reduce(UInt32.zero) { ($0 << 8) | UInt32($1) }
        return box(code, in: bounds, file: file)
    }

    private static func box(_ type: UInt32, in bounds: Range<UInt64>, file: FileHandle) -> Range<UInt64>? {
        var offset = bounds.lowerBound
        while bounds.upperBound - offset >= 8 {
            guard let header = bytes(8, at: offset, file: file) else { return nil }
            let shortSize = UInt64(header.prefix(4).reduce(UInt32.zero) { ($0 << 8) | UInt32($1) })
            let code = header.suffix(4).reduce(UInt32.zero) { ($0 << 8) | UInt32($1) }
            let headerSize: UInt64 = shortSize == 1 ? 16 : 8
            let remaining = bounds.upperBound - offset
            let size: UInt64
            switch shortSize {
            case 0: size = remaining
            case 1:
                guard remaining >= 16, let large = bytes(8, at: offset + 8, file: file) else { return nil }
                size = large.reduce(UInt64.zero) { ($0 << 8) | UInt64($1) }
            default: size = shortSize
            }
            guard size >= headerSize, size <= remaining else { return nil }
            if code == type { return (offset + headerSize)..<(offset + size) }
            offset += size
        }
        return nil
    }

    private static func read32(at offset: UInt64, file: FileHandle) -> UInt32? {
        bytes(4, at: offset, file: file)?.reduce(UInt32.zero) { ($0 << 8) | UInt32($1) }
    }

    private static func bytes(_ count: Int, at offset: UInt64, file: FileHandle) -> Data? {
        do {
            try file.seek(toOffset: offset)
            guard let data = try file.read(upToCount: count), data.count == count else { return nil }
            return data
        } catch {
            return nil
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
