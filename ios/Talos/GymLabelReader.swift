import Foundation
import ImageIO
import TalosCore
import Vision

/// Reads printed machine labels from a bounded photo entirely on the phone.
enum GymLabelReader {
    enum Failure: Error { case unreadable }

    static func read(_ data: Data) async throws -> [String] {
        let worker = Task.detached(priority: .userInitiated) {
            try Task.checkCancellation()
            let options: [String: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways as String: true,
                kCGImageSourceCreateThumbnailWithTransform as String: true,
                kCGImageSourceThumbnailMaxPixelSize as String: 2_400,
            ]
            guard !data.isEmpty, data.count <= LocalPhoto.maximumImageBytes,
                  let source = CGImageSourceCreateWithData(data as CFData, nil),
                  let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
                throw Failure.unreadable
            }
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = false
            let supported = try request.supportedRecognitionLanguages()
            let languages = ["en", "bg", "ru", "uk"].compactMap { prefix in
                supported.first { $0 == prefix || $0.hasPrefix(prefix + "-") }
            }
            if !languages.isEmpty { request.recognitionLanguages = languages }
            try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
            try Task.checkCancellation()
            let lines = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
            return GymEquipment.detect(inText: lines)
        }
        return try await withTaskCancellationHandler { try await worker.value } onCancel: { worker.cancel() }
    }
}
