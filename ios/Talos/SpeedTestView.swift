import SwiftUI
import TalosCore

#if TALOS_CAMERA
import AVFoundation
import UIKit
#endif

struct SpeedTestView: View {
    @Environment(ClubAccount.self) private var account
    @AppStorage("field.speedMode") private var mode = FieldMeasurement.Tool.sprint
    @AppStorage("field.speedStart") private var start = SpeedTrial.Start.cue
    @AppStorage("field.speedDistance") private var distance = "20"
    @AppStorage("field.speedAgility") private var agility = SpeedTrial.Agility.fiveOhFive
    @State private var trial: SpeedTrial?
    @State private var result: FieldMeasurement?
    @State private var invalidDistance = false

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
                Section {
                    Picker(selection: $mode) {
                        ForEach([FieldMeasurement.Tool.sprint, .agility, .reaction]) { tool in
                            toolName(tool).tag(tool)
                        }
                    } label: { fieldText("field.speed.mode") }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("speed-test-mode")
                    if mode == .sprint {
                        Picker(selection: $start) {
                            fieldText("field.speed.cue").tag(SpeedTrial.Start.cue)
                            fieldText("field.speed.crossing").tag(SpeedTrial.Start.crossing)
                        } label: { fieldText("field.speed.startMode") }
                        TextField(text: $distance) { fieldText("field.speed.distance") }
                            .keyboardType(.decimalPad)
                            .accessibilityIdentifier("speed-sprint-distance")
                        if invalidDistance { fieldText("field.speed.badDistance").foregroundStyle(.secondary) }
                    } else if mode == .agility {
                        Picker(selection: $agility) {
                            fieldText("field.speed.505").tag(SpeedTrial.Agility.fiveOhFive)
                            fieldText("field.speed.tTest").tag(SpeedTrial.Agility.tTest)
                        } label: { fieldText("field.speed.agilityTest") }
                    }
                    fieldText(setup)
                } footer: {
                    fieldText(mode == .reaction ? "field.speed.reactionLimits" : "field.speed.limits")
                }
                #if TALOS_CAMERA
                Button(action: openCamera) { fieldText("field.openCamera") }
                    .accessibilityIdentifier("speed-open-camera")
                #else
                fieldText("field.cameraUnavailable")
                #endif
            }
        }
        .navigationTitle(fieldText("field.speed"))
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: distance) { _, _ in invalidDistance = false }
        #if TALOS_CAMERA
        .fullScreenCover(item: $trial) { configured in
            SpeedCameraView(trial: configured) { measurement in
                result = measurement
                trial = nil
            }
        }
        #endif
        .privacySensitive()
    }

    private var setup: LocalizedStringKey {
        switch mode {
        case .sprint: start == .cue ? "field.speed.sprintCueSetup" : "field.speed.sprintCrossingSetup"
        case .agility: agility == .fiveOhFive ? "field.speed.505Setup" : "field.speed.tTestSetup"
        default: "field.speed.reactionSetup"
        }
    }

    private func openCamera() {
        let metres: Double? = mode == .sprint
            ? Double(distance.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: "."))
            : 20
        guard let metres, (1...400).contains(metres) else { invalidDistance = true; return }
        trial = SpeedTrial(tool: mode, start: start, distance: metres, agility: agility)
    }
}

#if TALOS_CAMERA
@MainActor
private struct SpeedCameraView: View {
    let trial: SpeedTrial
    let finish: (FieldMeasurement) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @Environment(\.locale) private var locale
    @State private var camera = SpeedCameraCapture()
    @State private var preview: (angle: CGFloat, mirrored: Bool)?
    @State private var guide: LocalizedStringKey?
    @State private var elapsed: Int64 = 0
    @State private var activity = 0.0
    @State private var aspect = CGFloat(0.75)
    @State private var runID: UUID?
    @State private var issue: LocalizedStringKey?
    @State private var denied = false
    @State private var attempt = 0
    @State private var ticket: UUID?
    @State private var previousIdleState: Bool?
    private var active: Bool { runID != nil }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let preview {
                        LiveFormPreview(session: camera.session, mirrored: preview.mirrored, angle: preview.angle)
                            .frame(height: 320)
                            .overlay { if trial.tool != .reaction { timingBand } }
                            .clipShape(RoundedRectangle(cornerRadius: 16))
                            .accessibilityHidden(true)
                        fieldText(issue ?? guide ?? "field.speed.ready").font(.headline)
                        if active, elapsed > 0 {
                            let time = (Double(elapsed) / 1_000).formatted(.number.precision(.fractionLength(2)).locale(locale))
                            fieldText("field.seconds \(time)").font(.title2.monospacedDigit())
                        }
                        Button(action: toggle) { fieldText(active ? "field.speed.stop" : "field.speed.start") }
                            .buttonStyle(SignalButtonStyle())
                    } else if let issue {
                        fieldText(issue)
                        if denied, let settings = URL(string: UIApplication.openSettingsURLString) {
                            Button { openURL(settings) } label: { fieldText("field.settings") }
                        } else {
                            Button("common.retry") { attempt += 1 }
                        }
                    } else {
                        ProgressView { fieldText("field.preparing") }
                    }
                }
                .frame(maxWidth: 560, alignment: .leading)
                .padding()
                .frame(maxWidth: .infinity)
            }
            .navigationTitle(toolName(trial.tool))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("common.cancel") { dismiss() } } }
        }
        .privacySensitive()
        .task(id: attempt) { await open() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { close("field.interrupted") }
            else if phase == .active, denied, AVCaptureDevice.authorizationStatus(for: .video) == .authorized { attempt += 1 }
        }
        .onReceive(NotificationCenter.default.publisher(for: AVCaptureSession.runtimeErrorNotification, object: camera.session)) { _ in
            if ticket != nil { close("field.cameraFailed") }
        }
        .onReceive(NotificationCenter.default.publisher(for: AVCaptureSession.wasInterruptedNotification, object: camera.session)) { _ in
            if ticket != nil { close("field.interrupted") }
        }
        .onDisappear { close(nil) }
    }

    private var timingBand: some View {
        GeometryReader { geometry in
            let width = min(geometry.size.width, geometry.size.height * aspect)
            let height = min(geometry.size.height, geometry.size.width / aspect)
            Rectangle()
                .fill(Color.yellow.opacity(min(0.65, 0.20 + activity * 2)))
                .frame(width: width * 0.08, height: height)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .allowsHitTesting(false)
    }

    private func toggle() {
        issue = nil
        elapsed = 0
        guide = nil
        activity = 0
        if active {
            runID = nil
            camera.stopTrial()
        } else {
            let id = UUID()
            runID = id
            camera.begin(trial, id: id)
        }
    }

    private func open() async {
        close(nil)
        denied = false
        guard SpeedCameraCapture.camera != nil else { close("field.cameraUnavailable"); return }
        let pending = UUID()
        ticket = pending
        let granted: Bool
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: granted = true
        case .notDetermined: granted = await AVCaptureDevice.requestAccess(for: .video)
        default: granted = false
        }
        guard !Task.isCancelled, ticket == pending, scenePhase != .background else { return }
        guard granted else { denied = true; close("field.cameraDenied"); return }
        camera.open { event in
            guard ticket == pending else { return }
            switch event {
            case .ready(let angle, let mirrored):
                preview = (angle, mirrored)
                aspect = angle.truncatingRemainder(dividingBy: 180) == 0 ? 4 / 3 : 3 / 4
                previousIdleState = UIApplication.shared.isIdleTimerDisabled
                UIApplication.shared.isIdleTimerDisabled = true
            case .progress(let id, let next, let milliseconds, let change, let ratio):
                guard runID == id else { return }
                guide = LocalizedStringKey("field.speed.guide." + next)
                elapsed = milliseconds
                activity = change
                aspect = ratio
            case .result(let id, let measurement):
                guard runID == id else { return }
                close(nil)
                finish(measurement)
            case .failure(let key, let id):
                guard id == nil || runID == id else { return }
                if preview == nil { close(LocalizedStringKey(key)) }
                else {
                    runID = nil
                    issue = LocalizedStringKey(key)
                }
            }
        }
    }

    private func close(_ key: LocalizedStringKey?) {
        ticket = nil
        preview = nil
        runID = nil
        issue = key
        camera.close()
        if let previousIdleState { UIApplication.shared.isIdleTimerDisabled = previousIdleState }
        previousIdleState = nil
    }
}
#endif
