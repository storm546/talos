import AVFoundation
import Combine
import SwiftUI
import TalosCore
import UIKit

@MainActor
struct FoodBarcodeCameraView: View {
    private enum Stage: Equatable { case preparing, reading, denied, restricted, unavailable, interrupted, failed }

    let onCode: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @State private var capture = FoodBarcodeCapture()
    @State private var device: AVCaptureDevice?
    @State private var stage = Stage.preparing
    @State private var attempt = 0
    @State private var generation: UUID?
    @State private var torchOn = false
    @State private var changingTorch = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    status
                    Button { dismiss() } label: { barcodeText("foodBarcode.manual") }
                        .buttonStyle(.borderedProminent)
                        .accessibilityIdentifier("food-barcode-manual")
                }
                .frame(maxWidth: 560, alignment: .leading)
                .padding()
                .frame(maxWidth: .infinity)
            }
            .navigationTitle(barcodeText("foodBarcode.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("common.cancel") { dismiss() }
                }
            }
        }
        .task(id: attempt) { await prepare() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background {
                stop()
                if stage != .unavailable { stage = .interrupted }
            } else if phase == .active, stage == .interrupted {
                attempt += 1
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: AVCaptureSession.runtimeErrorNotification,
                                                         object: capture.session).receive(on: DispatchQueue.main)) { _ in
            guard generation != nil else { return }
            stop()
            stage = .failed
        }
        .onDisappear { stop() }
    }

    @ViewBuilder
    private var status: some View {
        switch stage {
        case .preparing, .interrupted:
            ProgressView { barcodeText("foodBarcode.cameraLoading") }
        case .reading:
            if let device {
                FoodBarcodePreview(session: capture.session, device: device)
                    .aspectRatio(4 / 3, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                    .accessibilityHidden(true)
                    .privacySensitive()
                barcodeText("foodBarcode.aim")
                if device.hasTorch {
                    Button(action: toggleTorch) { barcodeText(torchOn ? "foodBarcode.torchOff" : "foodBarcode.torchOn") }
                        .buttonStyle(.bordered)
                        .disabled(changingTorch)
                }
            }
        case .denied:
            barcodeText("foodBarcode.denied")
            Button {
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            } label: { barcodeText("foodBarcode.settings") }
        case .restricted:
            barcodeText("foodBarcode.restricted")
        case .unavailable:
            barcodeText("foodBarcode.unavailable")
        case .failed:
            barcodeText("foodBarcode.cameraFailed")
            Button { attempt += 1 } label: { Text("common.retry") }
        }
    }

    private func prepare() async {
        let id = UUID()
        generation = id
        stage = .preparing
        guard let rearCamera = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) else {
            stage = .unavailable
            return
        }
        let status = AVCaptureDevice.authorizationStatus(for: .video)
        let authorized = switch status {
        case .authorized: true
        case .notDetermined: await AVCaptureDevice.requestAccess(for: .video)
        default: false
        }
        guard !Task.isCancelled, generation == id, scenePhase != .background else { return }
        guard authorized else {
            stage = status == .restricted ? .restricted : .denied
            return
        }
        device = rearCamera
        capture.start(rearCamera) { success in
            guard generation == id else { return }
            stage = success ? .reading : .failed
        } onCode: { code in
            guard generation == id, scenePhase != .background else { return }
            stop()
            onCode(code)
        }
    }

    private func stop() {
        generation = nil
        torchOn = false
        changingTorch = false
        capture.stop()
    }

    private func toggleTorch() {
        let id = generation
        changingTorch = true
        capture.setTorch(!torchOn) { isOn in
            guard generation == id else { return }
            torchOn = isOn
            changingTorch = false
        }
    }
}

private struct FoodBarcodePreview: UIViewRepresentable {
    let session: AVCaptureSession
    let device: AVCaptureDevice

    final class Preview: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
        var rotation: AVCaptureDevice.RotationCoordinator?
        var observation: NSKeyValueObservation?

        func rotate(to angle: CGFloat) {
            if let connection = previewLayer.connection, connection.isVideoRotationAngleSupported(angle) {
                connection.videoRotationAngle = angle
            }
        }
    }

    func makeUIView(context: Context) -> Preview {
        let view = Preview()
        view.previewLayer.session = session
        view.previewLayer.videoGravity = .resizeAspectFill
        let rotation = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: view.previewLayer)
        view.rotation = rotation
        view.observation = rotation.observe(\.videoRotationAngleForHorizonLevelPreview, options: [.initial, .new]) {
            [weak view] coordinator, _ in
            let angle = coordinator.videoRotationAngleForHorizonLevelPreview
            Task { @MainActor in view?.rotate(to: angle) }
        }
        return view
    }

    func updateUIView(_ uiView: Preview, context: Context) {}
}

/// Configure, start and stop on one queue. AVFoundation supplies decoded metadata without recording video.
private final class FoodBarcodeCapture: NSObject, AVCaptureMetadataOutputObjectsDelegate, @unchecked Sendable {
    let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "cloud.stormlabs.talos.food-barcode")
    private let output = AVCaptureMetadataOutput()
    private var device: AVCaptureDevice?
    private var onCode: (@MainActor (String) -> Void)?

    func start(_ camera: AVCaptureDevice, onReady: @escaping @MainActor (Bool) -> Void,
               onCode: @escaping @MainActor (String) -> Void) {
        queue.async {
            do {
                if self.device == nil { try self.configure(camera) }
                self.onCode = onCode
                if !self.session.isRunning { self.session.startRunning() }
                let ready = self.session.isRunning
                if !ready { self.onCode = nil }
                Task { @MainActor in onReady(ready) }
            } catch {
                self.onCode = nil
                Task { @MainActor in onReady(false) }
            }
        }
    }

    func stop() {
        queue.async {
            self.onCode = nil
            _ = self.applyTorch(false)
            if self.session.isRunning { self.session.stopRunning() }
        }
    }

    func setTorch(_ enabled: Bool, onCompletion: @escaping @MainActor (Bool) -> Void) {
        queue.async {
            let isOn = self.applyTorch(enabled)
            Task { @MainActor in onCompletion(isOn) }
        }
    }

    private func applyTorch(_ enabled: Bool) -> Bool {
        guard let device, device.hasTorch, device.isTorchAvailable else { return false }
        do {
            try device.lockForConfiguration()
            defer { device.unlockForConfiguration() }
            let mode: AVCaptureDevice.TorchMode = enabled ? .on : .off
            if device.isTorchModeSupported(mode) { device.torchMode = mode }
        } catch { return device.torchMode == .on }
        return device.torchMode == .on
    }

    private func configure(_ camera: AVCaptureDevice) throws {
        let input = try AVCaptureDeviceInput(device: camera)
        guard session.canAddInput(input) else { throw CaptureError.configuration }
        session.addInput(input)
        guard session.canAddOutput(output) else {
            session.removeInput(input)
            throw CaptureError.configuration
        }
        session.addOutput(output)
        let productCodes: [AVMetadataObject.ObjectType] = [.ean13, .ean8, .upce]
        let enabled = productCodes.filter { output.availableMetadataObjectTypes.contains($0) }
        guard !enabled.isEmpty else {
            session.removeOutput(output)
            session.removeInput(input)
            throw CaptureError.configuration
        }
        output.setMetadataObjectsDelegate(self, queue: queue)
        output.metadataObjectTypes = enabled
        device = camera
    }

    func metadataOutput(_ output: AVCaptureMetadataOutput, didOutput items: [AVMetadataObject],
                        from connection: AVCaptureConnection) {
        guard let onCode else { return }
        for item in items {
            guard let barcode = item as? AVMetadataMachineReadableCodeObject,
                  let digits = barcode.stringValue,
                  let code = FoodBarcode.capturedDigits(digits, isEAN13: barcode.type == .ean13) else { continue }
            self.onCode = nil
            Task { @MainActor in onCode(code) }
            break
        }
    }

    private enum CaptureError: Error { case configuration }
}
