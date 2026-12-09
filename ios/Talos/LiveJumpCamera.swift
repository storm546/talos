import AVFoundation
import AudioToolbox
import SwiftUI
import TalosCore
import UIKit

@MainActor
struct LiveJumpCameraView: View {
    let instructions: Text
    var requiredRate: Int? = nil
    let onRecord: (ImportedJumpMovie, Int, ReadinessJumpObservation?) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var camera = LiveJumpCameraModel()

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if camera.isShowingPreview {
                        JumpCameraPreview(session: camera.session)
                            .frame(height: 320)
                            .clipShape(RoundedRectangle(cornerRadius: 16))
                            .accessibilityHidden(true)
                    }
                    instructions
                    if camera.stage == .ready {
                        if let requiredRate {
                            cameraText("jumpCapture.camera.rate \(requiredRate)")
                        } else {
                            Picker(selection: Binding(get: { camera.selectedRate }, set: camera.select)) {
                                ForEach(camera.rates, id: \.self) { rate in
                                    cameraText("jumpCapture.camera.rate \(rate)").tag(rate)
                                }
                            } label: { cameraText("jumpCapture.camera.frameRate") }
                        }
                        Text("jumpCapture.camera.countdownNote", tableName: "JumpCapture")
                            .foregroundStyle(.secondary)
                        Button { camera.countDown() } label: { cameraText("jumpCapture.camera.start") }
                            .buttonStyle(.borderedProminent)
                            .disabled(camera.configuring)
                            .accessibilityIdentifier("jump-camera-start")
                    } else if camera.stage == .recording || camera.stage == .cue {
                        cameraText(camera.stage == .cue ? "jumpCapture.camera.go" : "jumpCapture.camera.recording")
                            .font(.title2.bold())
                        Button { camera.stop() } label: { cameraText("jumpCapture.camera.stop") }
                            .buttonStyle(.borderedProminent)
                            .accessibilityIdentifier("jump-camera-stop")
                    } else {
                        status
                    }
                }
                .frame(maxWidth: 560, alignment: .leading)
                .padding()
                .frame(maxWidth: .infinity)
            }
            .navigationTitle(cameraText("jumpCapture.camera.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { cameraText("jumpCapture.cancel") }
                }
            }
        }
        .task {
            await camera.prepare(requiredRate: requiredRate)
        }
        .onChange(of: camera.finished?.id) { _, _ in
            guard let result = camera.takeResult() else { return }
            onRecord(result.movie, result.rate, result.startedAt)
            dismiss()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { dismiss() }
            if phase == .active, camera.stage == .denied,
               AVCaptureDevice.authorizationStatus(for: .video) == .authorized {
                Task { await camera.prepare(requiredRate: requiredRate) }
            }
        }
        .onDisappear { camera.close() }
    }

    @ViewBuilder
    private var status: some View {
        switch camera.stage {
        case .preparing:
            ProgressView { cameraText("jumpCapture.camera.preparing") }
        case .countdown(let value):
            Text(value, format: .number)
                .font(.largeTitle.bold().monospacedDigit())
                .accessibilityLabel(cameraText("jumpCapture.camera.count \(value)"))
        case .saving:
            ProgressView { cameraText("jumpCapture.camera.saving") }
        case .denied:
            cameraText("jumpCapture.camera.denied")
            Button {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            } label: { cameraText("jumpCapture.camera.settings") }
        case .unavailable:
            cameraText("jumpCapture.camera.unavailable")
        case .failed:
            cameraText("jumpCapture.camera.failed")
            Button { Task { await camera.prepare(requiredRate: requiredRate) } } label: { cameraText("jumpCapture.camera.retry") }
        case .ready, .recording, .cue:
            EmptyView()
        }
    }
}

@MainActor
private struct JumpCameraPreview: UIViewRepresentable {
    let session: AVCaptureSession

    func makeUIView(context: Context) -> Preview {
        let view = Preview()
        view.previewLayer.session = session
        view.previewLayer.videoGravity = .resizeAspect
        return view
    }

    func updateUIView(_ uiView: Preview, context: Context) {
        if let connection = uiView.previewLayer.connection, connection.isVideoRotationAngleSupported(90) {
            connection.videoRotationAngle = 90
        }
    }

    final class Preview: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }

        var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    }
}

@MainActor
private final class LiveJumpCameraModel: ObservableObject {
    enum Stage: Equatable {
        case preparing, ready, countdown(Int), recording, cue, saving, denied, unavailable, failed
    }

    struct Output: Identifiable {
        let id = UUID()
        let movie: ImportedJumpMovie
        let rate: Int
        let startedAt: ReadinessJumpObservation?
    }

    @Published private(set) var stage = Stage.preparing
    @Published private(set) var rates: [Int] = []
    @Published private(set) var selectedRate = 60
    @Published private(set) var configuring = false
    @Published private(set) var finished: Output?
    private let preferenceKey = "jumpCamera.captureRate"
    private var sequence: Task<Void, Never>?
    private var closed = false
    private let recorder = JumpMovieRecorder()

    var session: AVCaptureSession { recorder.session }
    var isShowingPreview: Bool {
        switch stage {
        case .ready, .countdown, .recording, .cue, .saving: true
        default: false
        }
    }

    func prepare(requiredRate: Int?) async {
        guard !closed else { return }
        stage = .preparing
        let authorized = switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: true
        case .notDetermined: await AVCaptureDevice.requestAccess(for: .video)
        default: false
        }
        guard !closed, !Task.isCancelled else { return }
        guard authorized else { stage = .denied; return }
        let preferredRate = UserDefaults.standard.integer(forKey: preferenceKey)
        recorder.prepare(preferredRate: preferredRate, requiredRate: requiredRate) { [weak self] result in
            guard let self, !closed else { return }
            switch result {
            case .success(let modes):
                rates = modes.rates
                selectedRate = modes.selected
                stage = .ready
            case .failure(.unavailable):
                stage = .unavailable
            case .failure:
                stage = .failed
            }
        }
    }

    func select(_ rate: Int) {
        guard stage == .ready, !configuring, rate != selectedRate else { return }
        configuring = true
        recorder.select(rate) { [weak self] applied in
            guard let self, !closed else { return }
            configuring = false
            if applied {
                selectedRate = rate
                UserDefaults.standard.set(rate, forKey: preferenceKey)
            } else {
                stage = .failed
            }
        }
    }

    func countDown() {
        guard stage == .ready, !configuring else { return }
        stage = .countdown(3)
        sequence = Task {
            for count in (1...3).reversed() {
                stage = .countdown(count)
                do { try await Task.sleep(for: .seconds(1)) }
                catch { return }
            }
            guard !closed, !Task.isCancelled else { return }
            start()
        }
    }

    func stop() {
        guard stage == .recording || stage == .cue else { return }
        stage = .saving
        sequence?.cancel()
        recorder.stop()
    }

    func takeResult() -> Output? {
        defer { finished = nil }
        return finished
    }

    func close() {
        closed = true
        sequence?.cancel()
        finished = nil
        recorder.close()
    }

    private func start() {
        stage = .saving
        let rate = selectedRate
        recorder.start(onStart: { [weak self] in
            guard let self, !closed else { return }
            stage = .recording
            sequence = Task {
                // Capture an upright baseline before telling the athlete to jump.
                do { try await Task.sleep(for: .seconds(1)) }
                catch { return }
                guard self.stage == .recording, !self.closed else { return }
                self.stage = .cue
                AudioServicesPlaySystemSound(1104)
                UINotificationFeedbackGenerator().notificationOccurred(.success)
            }
        }, completion: { [weak self] result in
            guard let self, !closed else { return }
            sequence?.cancel()
            switch result {
            case .success(let result):
                finished = Output(movie: result.movie, rate: rate, startedAt: result.startedAt)
            case .failure: stage = .failed
            }
        })
    }
}

/// Mutate capture state and the session on the dedicated serial queue. Only the preview attaches on the main actor.
private final class JumpMovieRecorder: NSObject, AVCaptureFileOutputRecordingDelegate, @unchecked Sendable {
    enum Failure: Error { case unavailable, configuration, recording }

    let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "cloud.stormlabs.talos.jump-camera")
    private let output = AVCaptureMovieFileOutput()
    private var device: AVCaptureDevice?
    private var formats: [Int: AVCaptureDevice.Format] = [:]
    private var movie: ImportedJumpMovie?
    private var recordingStartedAt: ReadinessJumpObservation?
    private var started: (@MainActor @Sendable () -> Void)?
    private var completed: (@MainActor @Sendable
        (Result<(movie: ImportedJumpMovie, startedAt: ReadinessJumpObservation?), Failure>) -> Void)?
    private var closed = false

    func prepare(preferredRate: Int, requiredRate: Int?,
                 completion: @escaping @MainActor @Sendable (Result<(rates: [Int], selected: Int), Failure>) -> Void) {
        queue.async {
            guard !self.closed else { return }
            do {
                if self.device == nil { try self.configure(rates: requiredRate.map { [$0] } ?? [60, 120, 240]) }
                let rates = self.formats.keys.sorted()
                guard let first = rates.first else { throw Failure.unavailable }
                let selected = rates.contains(preferredRate) ? preferredRate : first
                try self.apply(selected)
                if !self.session.isRunning { self.session.startRunning() }
                guard self.session.isRunning else { throw Failure.configuration }
                Task { @MainActor in completion(.success((rates, selected))) }
            } catch {
                let reason = error as? Failure ?? .configuration
                Task { @MainActor in completion(.failure(reason)) }
            }
        }
    }

    func select(_ rate: Int, completion: @escaping @MainActor @Sendable (Bool) -> Void) {
        queue.async {
            guard !self.closed else { return }
            let applied: Bool
            do { try self.apply(rate); applied = true }
            catch { applied = false }
            Task { @MainActor in completion(applied) }
        }
    }

    func start(onStart: @escaping @MainActor @Sendable () -> Void,
               completion: @escaping @MainActor @Sendable
                   (Result<(movie: ImportedJumpMovie, startedAt: ReadinessJumpObservation?), Failure>) -> Void) {
        queue.async {
            guard !self.closed, self.session.isRunning, !self.output.isRecording, self.movie == nil else {
                Task { @MainActor in completion(.failure(.recording)) }
                return
            }
            do {
                let movie = try ImportedJumpMovie.makeTemporary(fileExtension: "mov")
                self.movie = movie
                self.started = onStart
                self.completed = completion
                self.output.startRecording(to: movie.url, recordingDelegate: self)
            } catch {
                Task { @MainActor in completion(.failure(.recording)) }
            }
        }
    }

    func stop() {
        queue.async {
            if self.output.isRecording { self.output.stopRecording() }
        }
    }

    func close() {
        queue.async {
            self.closed = true
            self.started = nil
            self.completed = nil
            if self.output.isRecording { self.output.stopRecording() }
            if self.session.isRunning { self.session.stopRunning() }
        }
    }

    func fileOutput(_ output: AVCaptureFileOutput, didStartRecordingTo fileURL: URL,
                    from connections: [AVCaptureConnection]) {
        let startedAt = ReadinessJumpObservation(date: Date(), timeZone: .current)
        queue.async {
            guard !self.closed, let started = self.started else { return }
            self.recordingStartedAt = startedAt
            Task { @MainActor in started() }
        }
    }

    func fileOutput(_ output: AVCaptureFileOutput, didFinishRecordingTo outputFileURL: URL,
                    from connections: [AVCaptureConnection], error: Error?) {
        let saved = error == nil || (error as NSError?)?.userInfo[AVErrorRecordingSuccessfullyFinishedKey] as? Bool == true
        queue.async {
            defer {
                self.movie = nil
                self.recordingStartedAt = nil
                self.started = nil
                self.completed = nil
            }
            guard !self.closed, let completed = self.completed else { return }
            guard saved, let movie = self.movie else {
                Task { @MainActor in completed(.failure(.recording)) }
                return
            }
            let startedAt = self.recordingStartedAt
            Task { @MainActor in completed(.success((movie, startedAt))) }
        }
    }

    private func configure(rates: [Int]) throws {
        guard let camera = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) else {
            throw Failure.unavailable
        }
        let input = try AVCaptureDeviceInput(device: camera)
        let formats = Self.supportedFormats(camera.formats, rates: rates)
        guard !formats.isEmpty else { throw Failure.unavailable }
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        session.sessionPreset = .inputPriority
        guard session.canAddInput(input) else { throw Failure.configuration }
        session.addInput(input)
        guard session.canAddOutput(output) else {
            session.removeInput(input)
            throw Failure.configuration
        }
        session.addOutput(output)
        output.maxRecordedDuration = CMTime(value: 10, timescale: 1)
        if let connection = output.connection(with: .video), connection.isVideoRotationAngleSupported(90) {
            connection.videoRotationAngle = 90
        }
        device = camera
        self.formats = formats
    }

    private func apply(_ rate: Int) throws {
        guard let device, let format = formats[rate] else { throw Failure.configuration }
        try device.lockForConfiguration()
        defer { device.unlockForConfiguration() }
        device.activeFormat = format
        let duration = CMTime(value: 1, timescale: Int32(rate))
        device.activeVideoMinFrameDuration = duration
        device.activeVideoMaxFrameDuration = duration
    }

    private static func supportedFormats(_ formats: [AVCaptureDevice.Format], rates: [Int]) -> [Int: AVCaptureDevice.Format] {
        let preferredHeights: [Int32] = [720, 1080]
        var choices: [Int: AVCaptureDevice.Format] = [:]
        for rate in rates {
            for height in preferredHeights {
                if let found = formats.first(where: { format in
                    let size = CMVideoFormatDescriptionGetDimensions(format.formatDescription)
                    return size.height == height && size.width * 9 == size.height * 16 &&
                        format.videoSupportedFrameRateRanges.contains {
                            $0.minFrameRate <= Double(rate) && Double(rate) <= $0.maxFrameRate
                        }
                }) {
                    choices[rate] = found
                    break
                }
            }
        }
        return choices
    }
}

enum JumpCaptureTiming {
    /// Require the selected fixed cadence at encoded presentation times, allowing normal rounding.
    static func matches(_ sampleTimes: [CMTime], duration: Double, rate: Int) -> Bool {
        guard [60, 120, 240].contains(rate), sampleTimes.count >= 2, duration.isFinite,
              let first = sampleTimes.first, let last = sampleTimes.last, first.isNumeric, last.isNumeric else {
            return false
        }
        let period = 1 / Double(rate)
        let span = (last - first).seconds
        let observedRate = Double(sampleTimes.count - 1) / span
        guard abs(observedRate - Double(rate)) <= Double(rate) * 0.03,
              first.seconds >= 0, first.seconds <= 2 * period,
              abs(span + 1 / observedRate - duration) <= max(0.005, 2 * period)
        else { return false }
        return zip(sampleTimes, sampleTimes.dropFirst()).allSatisfy { a, b in
            a.isNumeric && b.isNumeric && (0.5 * period...1.5 * period).contains((b - a).seconds)
        }
    }
}

private func cameraText(_ key: LocalizedStringKey) -> Text {
    Text(key, tableName: "JumpCapture")
}
