import AVFoundation
import SwiftUI
import UIKit

@MainActor
struct FoodNutritionLabelCamera: View {
    private enum Stage { case preparing, ready, unavailable, denied, restricted }

    let onPhoto: (Data?) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @State private var stage = Stage.preparing

    var body: some View {
        Group {
            if case .ready = stage {
                PhotoCapture(onPhoto: onPhoto, onCancel: { dismiss() }).ignoresSafeArea()
            } else {
                NavigationStack {
                    Form {
                        switch stage {
                        case .preparing: ProgressView()
                        case .ready: EmptyView()
                        case .unavailable: nutritionLabelText("foodNutritionLabel.cameraUnavailable")
                        case .restricted: nutritionLabelText("foodNutritionLabel.cameraRestricted")
                        case .denied:
                            nutritionLabelText("foodNutritionLabel.cameraDenied")
                            Button {
                                if let settings = URL(string: UIApplication.openSettingsURLString) { openURL(settings) }
                            } label: { nutritionLabelText("foodNutritionLabel.settings") }
                        }
                    }
                    .navigationTitle(nutritionLabelText("foodNutritionLabel.camera"))
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) { Button("common.cancel") { dismiss() } }
                    }
                }
            }
        }
        .task { await prepare() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active, case .denied = stage,
               AVCaptureDevice.authorizationStatus(for: .video) == .authorized {
                Task { await prepare() }
            }
        }
    }

    private func prepare() async {
        guard UIImagePickerController.isSourceTypeAvailable(.camera),
              UIImagePickerController.isCameraDeviceAvailable(.rear) else {
            stage = .unavailable
            return
        }
        let status = AVCaptureDevice.authorizationStatus(for: .video)
        let permitted = switch status {
        case .authorized: true
        case .notDetermined: await AVCaptureDevice.requestAccess(for: .video)
        default: false
        }
        guard !Task.isCancelled, scenePhase != .background else { return }
        stage = permitted ? .ready : status == .restricted ? .restricted : .denied
    }

    private struct PhotoCapture: UIViewControllerRepresentable {
        let onPhoto: (Data?) -> Void
        let onCancel: () -> Void

        func makeUIViewController(context: Context) -> UIImagePickerController {
            let picker = UIImagePickerController()
            picker.sourceType = .camera
            picker.cameraDevice = .rear
            picker.cameraCaptureMode = .photo
            picker.delegate = context.coordinator
            return picker
        }

        func updateUIViewController(_ picker: UIImagePickerController, context: Context) {}

        func makeCoordinator() -> Coordinator { Coordinator(onPhoto: onPhoto, onCancel: onCancel) }

        @MainActor
        final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
            let onPhoto: (Data?) -> Void
            let onCancel: () -> Void

            init(onPhoto: @escaping (Data?) -> Void, onCancel: @escaping () -> Void) {
                self.onPhoto = onPhoto
                self.onCancel = onCancel
            }

            func imagePickerController(_ picker: UIImagePickerController,
                                       didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
                guard let photo = info[.originalImage] as? UIImage,
                      photo.size.width > 0, photo.size.height > 0 else { onPhoto(nil); return }
                let scale = min(1, 2_400 / max(photo.size.width, photo.size.height))
                let size = CGSize(width: photo.size.width * scale, height: photo.size.height * scale)
                let format = UIGraphicsImageRendererFormat()
                format.scale = 1
                let bytes = UIGraphicsImageRenderer(size: size, format: format).jpegData(withCompressionQuality: 0.9) { _ in
                    photo.draw(in: CGRect(origin: .zero, size: size))
                }
                onPhoto(bytes)
            }

            func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { onCancel() }
        }
    }
}
