import AVFoundation
import AudioToolbox
import Combine
import SwiftUI
import TalosCore
import UIKit

@MainActor
struct FieldTestView: View {
    let balance: Bool

    @AppStorage("field.joint") private var joint = FieldMeasurement.Tool.knee
    @State private var capturing = false
    @State private var result: FieldMeasurement?
    @Environment(ClubAccount.self) private var account

    private var tool: FieldMeasurement.Tool { balance ? .balance : joint }

    var body: some View {
        List {
            if let result {
                FieldMeasurementRows(result: result)
                if account.session?.user.role == "athlete" {
                    Section {
                        FieldMeasurementUpload(result: result, pending: false) {}
                    } footer: { fieldText("field.metricsOnly") }
                }
                Button { self.result = nil } label: { fieldText("field.again") }
            } else {
                if !balance {
                    Picker(selection: $joint) {
                        ForEach(FieldMeasurement.Tool.allCases.filter { $0.jointKey != nil }) { choice in
                            toolName(choice).tag(choice)
                        }
                    } label: { fieldText("field.joint") }
                    .accessibilityIdentifier("field-joint")
                }
                Section {
                    fieldText(balance ? "field.balanceSetup" : tool.sideView ? "field.sideSetup" : "field.frontSetup")
                    fieldText(LocalizedStringKey("field.setup." + tool.rawValue))
                } footer: {
                    fieldText(balance ? "field.balanceLimits" : "field.romLimits")
                }
                #if TALOS_CAMERA
                Button { capturing = true } label: {
                    Label { fieldText("field.openCamera") } icon: { Image(systemName: "video") }
                }
                .accessibilityIdentifier("field-open-camera")
                #else
                fieldText("field.cameraUnavailable")
                #endif
            }
        }
        .navigationTitle(fieldText(balance ? "field.balance" : "field.rom"))
        .navigationBarTitleDisplayMode(.inline)
        .privacySensitive()
        #if TALOS_CAMERA
        .fullScreenCover(isPresented: $capturing) {
            FieldTestCamera(tool: tool) { measurement in
                result = measurement
                capturing = false
            }
        }
        #endif
    }
}

#if TALOS_CAMERA
@MainActor
private struct FieldTestCamera: View {
    let tool: FieldMeasurement.Tool
    let finish: (FieldMeasurement) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.locale) private var locale
    @State private var camera = LiveFormCapture()
    @State private var ticket: UUID?
    @State private var attempt = 0
    @State private var progress: LiveFormCapture.FieldProgress?
    @State private var preview: (mirrored: Bool, angle: CGFloat)?
    @State private var issue: LocalizedStringKey?
    @State private var denied = false
    @State private var idleWasDisabled: Bool?
    @State private var speech = AVSpeechSynthesizer()

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let preview {
                        LiveFormPreview(session: camera.session, mirrored: preview.mirrored, angle: preview.angle)
                            .frame(height: 320)
                            .background(.black, in: RoundedRectangle(cornerRadius: 16))
                            .clipShape(RoundedRectangle(cornerRadius: 16))
                            .accessibilityHidden(true)
                        if let progress {
                            fieldText(progress.guide == "countdown" ? "field.countdown \(progress.countdown)" :
                                LocalizedStringKey("field.guide." + progress.guide)).font(.headline)
                            if progress.elapsedMs > 0 {
                                fieldText("field.seconds \(reading(Double(progress.elapsedMs) / 1_000))").monospacedDigit()
                            }
                            if let left = progress.leftDeg {
                                fieldText("field.leftAngle \(reading(left))").monospacedDigit()
                            }
                            if let right = progress.rightDeg {
                                fieldText("field.rightAngle \(reading(right))").monospacedDigit()
                            }
                        }
                        Button { camera.finishField() } label: { fieldText("field.finish") }
                            .buttonStyle(.borderedProminent)
                    } else if let issue {
                        fieldText(issue)
                        if denied {
                            Button {
                                if let settings = URL(string: UIApplication.openSettingsURLString) { openURL(settings) }
                            } label: { fieldText("field.settings") }
                        }
                        Button { attempt += 1 } label: { Text("common.retry") }
                    } else {
                        ProgressView { fieldText("field.preparing") }
                    }
                }
                .frame(maxWidth: 560, alignment: .leading)
                .padding()
                .frame(maxWidth: .infinity)
            }
            .navigationTitle(toolName(tool))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("common.cancel") { dismiss() } }
            }
        }
        .privacySensitive()
        .task(id: attempt) { await open() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { stop("field.interrupted") }
            else if phase == .active, denied, AVCaptureDevice.authorizationStatus(for: .video) == .authorized {
                attempt += 1
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: AVCaptureSession.runtimeErrorNotification, object: camera.session)) { _ in
            if ticket != nil { stop("field.cameraFailed") }
        }
        .onReceive(NotificationCenter.default.publisher(for: AVCaptureSession.wasInterruptedNotification, object: camera.session)) { _ in
            if ticket != nil { stop("field.interrupted") }
        }
        .onDisappear { stop(nil) }
    }

    private func reading(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...1)).locale(locale))
    }

    private func open() async {
        stop(nil)
        denied = false
        guard LiveFormCapture.camera != nil else { stop("field.cameraUnavailable"); return }
        let current = UUID()
        ticket = current
        let granted: Bool
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: granted = true
        case .notDetermined: granted = await AVCaptureDevice.requestAccess(for: .video)
        default: granted = false
        }
        guard !Task.isCancelled, ticket == current, scenePhase != .background else { return }
        guard granted else { denied = true; stop("field.cameraDenied"); return }

        camera.open(fieldTool: tool) { event in
            guard ticket == current else { return }
            switch event {
            case .ready(let mirrored, let angle):
                preview = (mirrored, angle)
                idleWasDisabled = UIApplication.shared.isIdleTimerDisabled
                UIApplication.shared.isIdleTimerDisabled = true
            case .fieldProgress(let next):
                if next.guide == "countdown", progress?.countdown != next.countdown {
                    AudioServicesPlaySystemSound(1104)
                } else if next.guide != progress?.guide, ["other_side", "hold", "lift_foot", "balance"].contains(next.guide) {
                    say(next.guide)
                }
                progress = next
                if let json = next.resultJSON {
                    do {
                        let measurement = try FieldMeasurement(metricsJSON: json, tool: tool)
                        stop(nil)
                        finish(measurement)
                    } catch { stop("field.cameraFailed") }
                }
            case .failed: stop("field.cameraFailed")
            case .unavailable: stop("field.cameraUnavailable")
            case .tooFewFrames: stop("field.noResult")
            case .frame, .finished: break
            }
        }
    }

    private func stop(_ message: LocalizedStringKey?) {
        ticket = nil
        preview = nil
        progress = nil
        issue = message
        camera.close()
        speech.stopSpeaking(at: .immediate)
        if let prior = idleWasDisabled {
            UIApplication.shared.isIdleTimerDisabled = prior
            idleWasDisabled = nil
        }
    }

    private func say(_ guide: String) {
        let language = locale.language.languageCode?.identifier == "bg" ? "bg" : "en"
        guard let voice = AVSpeechSynthesisVoice(language: language == "bg" ? "bg-BG" : "en-US"),
              let path = Bundle.main.path(forResource: language, ofType: "lproj"), let bundle = Bundle(path: path) else { return }
        let key = "field.guide." + guide
        let utterance = AVSpeechUtterance(string: bundle.localizedString(forKey: key, value: nil, table: "FieldTests"))
        utterance.voice = voice
        speech.stopSpeaking(at: .immediate)
        speech.speak(utterance)
    }
}
#endif

func fieldText(_ key: LocalizedStringKey) -> Text { Text(key, tableName: "FieldTests") }

func toolName(_ tool: FieldMeasurement.Tool) -> Text {
    fieldText(LocalizedStringKey("field.tool." + tool.rawValue))
}

struct FieldTestLinks: View {
    var body: some View {
        NavigationLink { FieldTestView(balance: false) } label: { fieldText("field.rom") }
        NavigationLink { FieldTestView(balance: true) } label: { fieldText("field.balance") }
        NavigationLink { SpeedTestView() } label: { fieldText("field.speed") }
    }
}
