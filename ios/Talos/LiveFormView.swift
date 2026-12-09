import AVFoundation
import AudioToolbox
import Combine
import SwiftUI
import UIKit

#if TALOS_CAMERA
@MainActor
struct LiveFormView: View {
    let exercise: RecordedFormExercise
    let side: String?
    var diagnostics: DiagnosticTiming? = nil
    let onFinish: (RecordedFormAnalysis) -> Void

    private enum Stage: Equatable { case preparing, camera, denied, unavailable, interrupted, tooFewFrames, failed }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @AppStorage("form.voice") private var voice = true
    @State private var camera = LiveFormCapture()
    @State private var speech = AVSpeechSynthesizer()
    @State private var stage = Stage.preparing
    @State private var attempt = 0
    @State private var activeID: UUID?
    @State private var snapshot: LiveFormTracker.Snapshot?
    @State private var mirrored = false
    @State private var angle = CGFloat(90)
    @State private var ending = false
    @State private var idleWasDisabled: Bool?

    private var bulgarian: Bool { locale.language.languageCode?.identifier == "bg" }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if stage == .camera { liveControls }
                    else { status }
                }
                .frame(maxWidth: 560, alignment: .leading)
                .padding()
                .frame(maxWidth: .infinity)
            }
            .navigationTitle(Text(verbatim: exercise.name(bulgarian: bulgarian)))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("common.cancel") { dismiss() }
                }
            }
        }
        .privacySensitive()
        .task(id: attempt) { await openCamera() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background {
                closeCamera()
                stage = .interrupted
            } else if phase == .active, stage == .denied,
                      AVCaptureDevice.authorizationStatus(for: .video) == .authorized {
                attempt += 1
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: AVCaptureSession.runtimeErrorNotification,
                                                        object: camera.session)) { _ in
            if stage == .camera { fail(.failed) }
        }
        .onReceive(NotificationCenter.default.publisher(for: AVCaptureSession.wasInterruptedNotification,
                                                        object: camera.session)) { _ in
            if stage == .camera { fail(.interrupted) }
        }
        .onDisappear { closeCamera() }
    }

    private var liveControls: some View {
        Group {
            LiveFormPreview(session: camera.session, mirrored: mirrored, angle: angle)
                .overlay {
                    if let snapshot { poseOverlay(snapshot) }
                }
                .frame(height: 320)
                .background(.black, in: RoundedRectangle(cornerRadius: 16))
                .clipShape(RoundedRectangle(cornerRadius: 16))
                .accessibilityHidden(true)
            if let snapshot {
                readout(snapshot)
                cue(snapshot.guide).font(.headline)
                if snapshot.running {
                    Button {
                        ending = true
                        camera.finishSet()
                    } label: { liveFormText("liveForm.stop") }
                    .buttonStyle(.borderedProminent)
                    .disabled(ending)
                    .accessibilityIdentifier("live-form-stop")
                } else if case .countdown = snapshot.guide {
                    Button { camera.startSet() } label: { liveFormText("liveForm.start") }
                        .buttonStyle(.borderedProminent)
                        .accessibilityIdentifier("live-form-start")
                }
            } else {
                ProgressView { liveFormText("liveForm.preparing") }
            }
            Text(verbatim: bulgarian ? exercise.setupBg : exercise.setupEn)
                .foregroundStyle(.secondary)
            Toggle(isOn: $voice) { liveFormText("liveForm.voice") }
                .onChange(of: voice) { _, enabled in
                    if !enabled { speech.stopSpeaking(at: .immediate) }
                }
        }
    }

    @ViewBuilder private var status: some View {
        switch stage {
        case .preparing: ProgressView { liveFormText("liveForm.preparing") }
        case .unavailable: liveFormText("liveForm.unavailable")
        case .denied:
            liveFormText("liveForm.denied")
            Button {
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            } label: { liveFormText("liveForm.settings") }
        case .interrupted, .tooFewFrames, .failed:
            liveFormText(stage == .interrupted ? "liveForm.interrupted" :
                         stage == .tooFewFrames ? "liveForm.tooFewFrames" : "liveForm.failed")
            Button { attempt += 1 } label: { Text("common.retry") }
        case .camera: EmptyView()
        }
    }

    @ViewBuilder private func readout(_ value: LiveFormTracker.Snapshot) -> some View {
        if exercise.isHold {
            let held = Double(value.holdMs) / 1000
            let inBand = Double(value.inBandMs) / 1000
            let style = FloatingPointFormatStyle<Double>(locale: locale).precision(.fractionLength(1))
            VStack(alignment: .leading, spacing: 4) {
                liveFormText("liveForm.held \(held.formatted(style))").font(.title.bold().monospacedDigit())
                liveFormText("liveForm.inBand \(inBand.formatted(style))").font(.subheadline)
            }
        } else {
            VStack(alignment: .leading, spacing: 4) {
                techniqueText("technique.completeCount \(value.complete)").font(.title.bold().monospacedDigit())
                techniqueText("technique.otherCounts \(value.partial) \(value.unclear)").font(.subheadline)
                if value.running { liveFormText("liveForm.provisional").font(.footnote).foregroundStyle(.secondary) }
            }
        }
    }

    private func cue(_ guide: LiveFormTracker.Guide) -> Text {
        switch guide {
        case .framing: liveFormText("liveForm.framing")
        case .angle: liveFormText("liveForm.angle")
        case .countdown(let seconds): liveFormText("liveForm.countdown \(seconds)")
        case .tracking: liveFormText("liveForm.tracking")
        case .cue(let key):
            if let check = exercise.checks.first(where: { $0.id == key }) {
                Text(verbatim: bulgarian ? check.cueBg : check.cueEn)
            } else {
                switch key {
                case "ready_position", "hold_position": liveFormText("liveForm.position")
                case "tracking_gap": liveFormText("liveForm.framing")
                case "too_fast": liveFormText("liveForm.slow")
                case "below_min_depth": liveFormText("liveForm.range")
                default: liveFormText("liveForm.tracking")
                }
            }
        }
    }

    private func poseOverlay(_ snapshot: LiveFormTracker.Snapshot) -> some View {
        Canvas { context, size in
            let aspect = CGFloat(snapshot.aspect)
            guard aspect.isFinite, aspect > 0 else { return }
            let width = min(size.width, size.height * aspect)
            let height = width / aspect
            let left = (size.width - width) / 2
            let top = (size.height - height) / 2
            let points = snapshot.points.map { point -> CGPoint? in
                guard point.visibility >= 0.5, (0...1).contains(point.x), (0...1).contains(point.y) else { return nil }
                let x = mirrored ? 1 - point.x : point.x
                return CGPoint(x: left + CGFloat(x) * width, y: top + CGFloat(point.y) * height)
            }
            let links = [(11, 12), (11, 13), (13, 15), (12, 14), (14, 16), (11, 23), (12, 24),
                         (23, 24), (23, 25), (25, 27), (24, 26), (26, 28), (27, 31), (28, 32)]
            let path = Path { path in
                for (a, b) in links {
                    if let first = points[a], let last = points[b] {
                        path.move(to: first)
                        path.addLine(to: last)
                    }
                }
            }
            context.stroke(path, with: .color(snapshot.running ? .yellow : .white), lineWidth: 2)
        }
    }

    private func openCamera() async {
        guard LiveFormCapture.camera != nil else { stage = .unavailable; return }
        let id = UUID()
        activeID = id
        stage = .preparing
        let status = AVCaptureDevice.authorizationStatus(for: .video)
        let granted = switch status {
        case .authorized: true
        case .notDetermined: await AVCaptureDevice.requestAccess(for: .video)
        default: false
        }
        guard activeID == id, !Task.isCancelled, scenePhase != .background else { return }
        guard granted else { stage = .denied; return }
        camera.open(exercise: exercise, side: side, diagnostics: diagnostics) { event in
            guard activeID == id else { return }
            switch event {
            case .ready(let mirrored, let angle):
                self.mirrored = mirrored
                self.angle = angle
                idleWasDisabled = UIApplication.shared.isIdleTimerDisabled
                UIApplication.shared.isIdleTimerDisabled = true
                stage = .camera
            case .frame(let next):
                announce(next, previous: snapshot)
                snapshot = next
            case .finished(let result):
                closeCamera()
                onFinish(result)
                dismiss()
            case .unavailable: fail(.unavailable)
            case .tooFewFrames: fail(.tooFewFrames)
            case .failed: fail(.failed)
        case .fieldProgress: break
            }
        }
    }

    private func fail(_ reason: Stage) {
        closeCamera()
        stage = reason
    }

    private func closeCamera() {
        activeID = nil
        snapshot = nil
        ending = false
        camera.close()
        speech.stopSpeaking(at: .immediate)
        if let idleWasDisabled { UIApplication.shared.isIdleTimerDisabled = idleWasDisabled }
        idleWasDisabled = nil
    }

    private func announce(_ next: LiveFormTracker.Snapshot, previous: LiveFormTracker.Snapshot?) {
        guard voice else { return }
        if !next.running, next.guide != previous?.guide, case .countdown(let seconds) = next.guide {
            say(seconds.formatted(.number.locale(locale)))
        } else if next.running && previous?.running != true {
            say(String(localized: "liveForm.begin", table: "LiveForm", locale: locale))
        } else if next.complete > (previous?.complete ?? 0) {
            say(next.complete.formatted(.number.locale(locale)))
        } else if !speech.isSpeaking, next.guide != previous?.guide, case .cue(let key) = next.guide,
                  let check = exercise.checks.first(where: { $0.id == key }) {
            say(bulgarian ? check.cueBg : check.cueEn)
        }
    }

    private func say(_ text: String) {
        guard let voice = AVSpeechSynthesisVoice(language: bulgarian ? "bg-BG" : "en-US") else {
            AudioServicesPlaySystemSound(1104)
            return
        }
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = voice
        speech.stopSpeaking(at: .immediate)
        speech.speak(utterance)
    }
}

@MainActor
struct LiveFormPreview: UIViewRepresentable {
    let session: AVCaptureSession
    let mirrored: Bool
    let angle: CGFloat

    final class Preview: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var video: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    }

    func makeUIView(context: Context) -> Preview {
        let view = Preview()
        view.video.session = session
        view.video.videoGravity = .resizeAspect
        return view
    }

    func updateUIView(_ uiView: Preview, context: Context) {
        guard let connection = uiView.video.connection else { return }
        if connection.isVideoRotationAngleSupported(angle) { connection.videoRotationAngle = angle }
        if connection.isVideoMirroringSupported {
            connection.automaticallyAdjustsVideoMirroring = false
            connection.isVideoMirrored = mirrored
        }
    }
}
#endif

func liveFormText(_ key: LocalizedStringKey) -> Text { Text(key, tableName: "LiveForm") }
