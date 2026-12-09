import AVFoundation
import TalosCore

struct SpeedTrial: Identifiable, Sendable {
    enum Start: String, CaseIterable, Sendable { case cue, crossing }
    enum Agility: String, CaseIterable, Sendable { case fiveOhFive = "505", tTest = "t_test" }

    let id = UUID()
    let tool: FieldMeasurement.Tool
    let start: Start
    let distance: Double
    let agility: Agility
}

#if TALOS_CAMERA
import TalosMovement

/// Uses only sampled luminance and presentation timestamps. The camera has no file output.
final class SpeedCameraCapture: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    enum Event: Sendable {
        case ready(angle: CGFloat, mirrored: Bool)
        case progress(id: UUID, guide: String, elapsed: Int64, activity: Double, aspect: CGFloat)
        case result(id: UUID, FieldMeasurement)
        case failure(String, id: UUID? = nil)
    }

    static var camera: AVCaptureDevice? {
        AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)
    }

    let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "cloud.stormlabs.talos.speed-camera", qos: .userInitiated)
    private let output = AVCaptureVideoDataOutput()
    private let host = CMClockGetHostTimeClock()
    private var receiver: (@MainActor @Sendable (Event) -> Void)?
    private var capture: SpeedFieldCapture?
    private var trial: SpeedTrial?
    private var trialID: UUID?
    private var tone: SpeedCue?
    private var previous: [UInt8] = []
    private var lastUpdate: Int64?
    private var lastGuide = ""

    func open(receive: @escaping @MainActor @Sendable (Event) -> Void) {
        queue.async {
            self.stopOnQueue()
            self.receiver = receive
            guard let camera = Self.camera else { self.fail("field.cameraUnavailable"); return }
            do {
                let angle = try LiveFormCapture.configure(session: self.session, camera: camera, output: self.output,
                    pixelFormat: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange, queue: self.queue, delegate: self)
                self.session.startRunning()
                guard self.session.isRunning else { self.fail("field.cameraFailed"); return }
                self.emit(.ready(angle: angle, mirrored: camera.position == .front))
            } catch {
                self.fail("field.cameraFailed")
            }
        }
    }

    func begin(_ trial: SpeedTrial, id: UUID) {
        queue.async {
            guard self.session.isRunning, self.capture == nil else { return }
            self.previous = []
            self.lastUpdate = nil
            self.trial = trial
            self.trialID = id
            let started = Self.milliseconds(CMClockGetTime(self.host))
            let capture = SpeedFieldCapture(kind: trial.tool.rawValue, start: trial.start.rawValue,
                                            distanceMetres: trial.distance, test: trial.agility.rawValue, startedMs: started)
            self.capture = capture
            if trial.tool == .sprint, trial.start == .cue {
                self.scheduleCue(capture, delay: Double.random(in: 3.5...5))
            }
        }
    }

    func stopTrial() {
        queue.async { self.resetTrial() }
    }

    func close() {
        queue.async { self.stopOnQueue() }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sample: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let capture, let trial, let trialID, let clock = session.synchronizationClock,
              let pixels = CMSampleBufferGetImageBuffer(sample) else { return }
        let timestamp = CMSyncConvertTime(CMSampleBufferGetPresentationTimeStamp(sample), from: clock, to: host)
        guard timestamp.isNumeric else { return }
        let time = Self.milliseconds(timestamp)
        let aspect = CGFloat(CVPixelBufferGetWidth(pixels)) / CGFloat(CVPixelBufferGetHeight(pixels))
        let current = Self.luminance(pixels, whole: trial.tool == .reaction, band: capture.bandFraction)
        guard !current.isEmpty else { return }
        var changed = 0
        if current.count == previous.count {
            for index in current.indices where abs(Int(current[index]) - Int(previous[index])) > capture.pixelChange {
                changed += 1
            }
        }
        previous = current
        let activity = Double(changed) / Double(current.count)
        let progress = capture.feed(timeMs: time, activity: activity)
        if progress.requestCue {
            scheduleCue(capture, delay: Double.random(in: 2...5))
            guard self.capture != nil else { return }
        }
        if let json = progress.resultJson {
            resetTrial()
            do {
                emit(.result(id: trialID, try FieldMeasurement(metricsJSON: Data(json.utf8), tool: trial.tool)))
            } catch {
                emit(.failure("field.noResult", id: trialID))
            }
        } else if ["false_start", "too_slow", "camera_gap"].contains(progress.guide) {
            resetTrial()
            emit(.failure("field.speed.guide." + progress.guide, id: trialID))
        } else if lastGuide != progress.guide || lastUpdate.map({ time - $0 >= 100 }) ?? true {
            lastGuide = progress.guide
            lastUpdate = time
            emit(.progress(id: trialID, guide: progress.guide, elapsed: progress.elapsedMs, activity: activity, aspect: aspect))
        }
    }

    private static func milliseconds(_ time: CMTime) -> Int64 {
        CMTimeConvertScale(time, timescale: 1_000, method: .roundTowardZero).value
    }

    private static func luminance(_ buffer: CVPixelBuffer, whole: Bool, band: Double) -> [UInt8] {
        guard CVPixelBufferIsPlanar(buffer), CVPixelBufferLockBaseAddress(buffer, .readOnly) == kCVReturnSuccess else {
            return []
        }
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddressOfPlane(buffer, 0)?.assumingMemoryBound(to: UInt8.self) else { return [] }
        let width = CVPixelBufferGetWidthOfPlane(buffer, 0)
        let height = CVPixelBufferGetHeightOfPlane(buffer, 0)
        let stride = CVPixelBufferGetBytesPerRowOfPlane(buffer, 0)
        let halfBand = min(width / 2, max(2, Int(Double(width) * band / 2)))
        let start = whole ? 0 : width / 2 - halfBand
        let end = whole ? width : width / 2 + halfBand
        var pixels: [UInt8] = []
        pixels.reserveCapacity(4_000)
        for y in Swift.stride(from: 0, to: height, by: whole ? 16 : 4) {
            for x in Swift.stride(from: start, to: end, by: whole ? 16 : 2) {
                pixels.append(base[y * stride + x])
            }
        }
        return pixels
    }

    private func scheduleCue(_ capture: SpeedFieldCapture, delay: Double) {
        do {
            let cue = try SpeedCue()
            tone = cue
            capture.setCue(timeMs: cue.schedule(delay: delay, countIn: trial?.tool == .sprint))
        } catch {
            let id = trialID
            resetTrial()
            emit(.failure("field.speed.audioFailed", id: id))
        }
    }

    private func emit(_ event: Event) {
        guard let receiver else { return }
        Task { @MainActor in receiver(event) }
    }

    private func fail(_ key: String) {
        emit(.failure(key))
        stopOnQueue()
    }

    private func resetTrial() {
        capture = nil
        trialID = nil
        tone?.stop()
        tone = nil
        previous = []
        lastGuide = ""
        lastUpdate = nil
    }

    private func stopOnQueue() {
        receiver = nil
        resetTrial()
        trial = nil
        LiveFormCapture.disconnect(session: session, output: output)
    }
}

private final class SpeedCue {
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let cue: AVAudioPCMBuffer
    private let countIn: AVAudioPCMBuffer
    private let audio = AVAudioSession.sharedInstance()
    private let category: AVAudioSession.Category
    private let mode: AVAudioSession.Mode
    private let options: AVAudioSession.CategoryOptions

    init() throws {
        guard let format = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1) else {
            throw ClubError.invalidResponse
        }
        cue = try Self.tone(format: format, frequency: 880, duration: 0.3)
        countIn = try Self.tone(format: format, frequency: 440, duration: 0.15)
        category = audio.category
        mode = audio.mode
        options = audio.categoryOptions
        do {
            try audio.setCategory(.playback, options: .mixWithOthers)
            try audio.setActive(true)
            engine.attach(player)
            engine.connect(player, to: engine.mainMixerNode, format: format)
            try engine.start()
        } catch {
            stop()
            throw error
        }
    }

    func schedule(delay: Double, countIn: Bool) -> Int64 {
        let start = CMClockGetTime(CMClockGetHostTimeClock()).seconds + 0.1
        let sampleRate = cue.format.sampleRate
        if countIn {
            player.scheduleBuffer(self.countIn, at: AVAudioTime(sampleTime: 0, atRate: sampleRate), options: [])
            player.scheduleBuffer(self.countIn, at: AVAudioTime(sampleTime: Int64(2 * sampleRate), atRate: sampleRate), options: [])
        }
        player.scheduleBuffer(cue, at: AVAudioTime(sampleTime: Int64(delay * sampleRate), atRate: sampleRate), options: [])
        player.play(at: AVAudioTime(hostTime: AVAudioTime.hostTime(forSeconds: start)))
        return Int64(((start + delay + audio.outputLatency) * 1_000).rounded())
    }

    func stop() {
        player.stop()
        engine.stop()
        try? audio.setCategory(category, mode: mode, options: options)
    }

    private static func tone(format: AVAudioFormat, frequency: Double, duration: Double) throws -> AVAudioPCMBuffer {
        let count = Int(format.sampleRate * duration)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(count)),
              let samples = buffer.floatChannelData?[0] else { throw ClubError.invalidResponse }
        for index in 0..<count {
            let fade = min(1, Double(min(index, count - index - 1)) / 192)
            samples[index] = Float(0.65 * fade * sin(2 * .pi * frequency * Double(index) / format.sampleRate))
        }
        buffer.frameLength = AVAudioFrameCount(count)
        return buffer
    }
}
#endif
