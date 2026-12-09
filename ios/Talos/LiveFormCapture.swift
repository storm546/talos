import AVFoundation

#if TALOS_CAMERA
import MediaPipeTasksVision

/// A video-data session with no file output. Inference and the shared tracker run in capture order.
final class LiveFormCapture: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    enum Event: Sendable {
        case ready(mirrored: Bool, angle: CGFloat)
        case frame(LiveFormTracker.Snapshot)
        case finished(RecordedFormAnalysis)
        case failed, unavailable, tooFewFrames
    }

    let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "cloud.stormlabs.talos.live-form", qos: .userInitiated)
    private let output = AVCaptureVideoDataOutput()
    private var landmarker: PoseLandmarker?
    private var tracker: LiveFormTracker?
    private var receiver: (@MainActor @Sendable (Event) -> Void)?
    private var firstTime: CMTime?
    private var lastTime: Int64?
    private var front = false
    private let absent = Array(repeating: RecordedPoseClip.Point(x: 0, y: 0, z: 0, visibility: 0), count: 33)

    static var camera: AVCaptureDevice? {
        AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front)
            ?? AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)
    }

    func open(exercise: RecordedFormExercise, side: String?, receive: @escaping @MainActor @Sendable (Event) -> Void) {
        queue.async {
            self.stopOnQueue()
            self.receiver = receive
            guard let camera = Self.camera,
                  let model = Bundle.main.path(forResource: "pose_landmarker_lite", ofType: "task") else {
                self.end(.unavailable)
                return
            }
            do {
                let angle = try self.configure(camera)
                self.front = camera.position == .front
                let options = PoseLandmarkerOptions()
                options.baseOptions.modelAssetPath = model
                options.runningMode = .video
                options.numPoses = 1
                options.minPoseDetectionConfidence = 0.5
                options.minPosePresenceConfidence = 0.5
                options.minTrackingConfidence = 0.5
                self.landmarker = try PoseLandmarker(options: options)
                self.tracker = LiveFormTracker(exercise: exercise, side: side)
                self.session.startRunning()
                guard self.session.isRunning else { self.end(.failed); return }
                self.emit(.ready(mirrored: self.front, angle: angle))
            } catch {
                RecordedPoseVideo.diagnostic(error, stage: "start live form camera")
                self.end(.failed)
            }
        }
    }

    func startSet() {
        queue.async {
            do { try self.tracker?.start() }
            catch { self.end(.failed) }
        }
    }

    func finishSet() {
        queue.async {
            guard let tracker = self.tracker, tracker.running else { return }
            do { self.end(.finished(try tracker.finish())) }
            catch { self.end(.tooFewFrames) }
        }
    }

    func close() {
        queue.async { self.stopOnQueue() }
    }

    private func configure(_ camera: AVCaptureDevice) throws -> CGFloat {
        let input = try AVCaptureDeviceInput(device: camera)
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        if session.canSetSessionPreset(.vga640x480) { session.sessionPreset = .vga640x480 }
        guard session.canAddInput(input) else { throw RecordedJumpError.analysisUnavailable }
        session.addInput(input)
        output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
        output.alwaysDiscardsLateVideoFrames = true
        guard session.canAddOutput(output) else { throw RecordedJumpError.analysisUnavailable }
        session.addOutput(output)
        guard let connection = output.connection(with: .video) else {
            throw RecordedJumpError.unsupportedOrientation
        }
        let rotation = AVCaptureDevice.RotationCoordinator(device: camera, previewLayer: nil)
        let horizon = rotation.videoRotationAngleForHorizonLevelCapture
        let angle = (horizon / 90).rounded() * 90
        guard connection.isVideoRotationAngleSupported(angle) else { throw RecordedJumpError.unsupportedOrientation }
        connection.videoRotationAngle = angle
        if connection.isVideoMirroringSupported {
            connection.automaticallyAdjustsVideoMirroring = false
            connection.isVideoMirrored = false
        }
        output.setSampleBufferDelegate(self, queue: queue)
        return angle
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sample: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let landmarker, let tracker, let pixels = CMSampleBufferGetImageBuffer(sample) else { return }
        let timestamp = CMSampleBufferGetPresentationTimeStamp(sample)
        guard timestamp.isNumeric else { return }
        if firstTime == nil { firstTime = timestamp }
        guard let firstTime else { return }
        let time = CMTimeConvertScale(timestamp - firstTime, timescale: 1_000, method: .roundTowardZero).value
        // Keep only the latest frames and avoid queuing inference above Android's usual live cadence.
        guard time >= 0, lastTime.map({ time - $0 >= 45 }) ?? true else { return }
        lastTime = time
        do {
            let result = try landmarker.detect(videoFrame: MPImage(pixelBuffer: pixels), timestampInMilliseconds: Int(time))
            let image = result.landmarks.first?.map {
                RecordedPoseClip.Point(x: $0.x, y: $0.y, z: $0.z, visibility: $0.visibility?.floatValue ?? 0)
            }
            let world = result.worldLandmarks.first?.map {
                RecordedPoseClip.Point(x: $0.x, y: $0.y, z: $0.z, visibility: $0.visibility?.floatValue ?? 0)
            }
            let aspect = Float(CVPixelBufferGetWidth(pixels)) / Float(CVPixelBufferGetHeight(pixels))
            let update: LiveFormTracker.Update
            if let image, let world, image.count == 33, world.count == 33 {
                update = try tracker.receive(time: time, image: image, world: world, aspect: aspect)
            } else {
                update = try tracker.receive(time: time, image: absent, world: absent, aspect: aspect)
            }
            switch update {
            case .frame(let snapshot): emit(.frame(snapshot))
            case .finished(let result): endAfterFrame(.finished(result))
            }
        } catch {
            RecordedPoseVideo.diagnostic(error, stage: "track live exercise form")
            endAfterFrame(.failed)
        }
    }

    private func endAfterFrame(_ event: Event) {
        // AVFoundation may wait for its delegate callback to return before it stops the session.
        landmarker = nil
        queue.async { self.end(event) }
    }

    private func emit(_ event: Event) {
        guard let receiver else { return }
        Task { @MainActor in receiver(event) }
    }

    private func end(_ event: Event) {
        emit(event)
        stopOnQueue()
    }

    private func stopOnQueue() {
        receiver = nil
        output.setSampleBufferDelegate(nil, queue: nil)
        if session.isRunning { session.stopRunning() }
        session.beginConfiguration()
        if session.outputs.contains(output) { session.removeOutput(output) }
        session.inputs.forEach { session.removeInput($0) }
        session.commitConfiguration()
        landmarker = nil
        tracker = nil
        firstTime = nil
        lastTime = nil
    }
}
#endif
