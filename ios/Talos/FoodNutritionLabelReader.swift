import Foundation
import ImageIO
import TalosCore
import Vision

enum FoodNutritionLabelReader {
    enum Failure: Error { case unreadable }
    static let maximumImageBytes = 40 * 1_024 * 1_024

    static func read(_ data: Data, prefersBulgarian: Bool) async throws -> FoodNutritionLabel {
        let worker = Task.detached(priority: .userInitiated) {
            try Task.checkCancellation()
            let options: [String: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways as String: true,
                kCGImageSourceCreateThumbnailWithTransform as String: true,
                kCGImageSourceThumbnailMaxPixelSize as String: 2_400,
            ]
            guard !data.isEmpty, data.count <= maximumImageBytes,
                  let source = CGImageSourceCreateWithData(data as CFData, nil),
                  let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
                throw Failure.unreadable
            }
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = false
            let supported = try request.supportedRecognitionLanguages()
            let cyrillic = ["bg", "ru", "uk"].compactMap { prefix in
                supported.first { $0 == prefix || $0.hasPrefix(prefix + "-") }
            }.first
            let english = supported.first { $0 == "en" || $0.hasPrefix("en-") }
            let languages = prefersBulgarian ? [cyrillic, english] : [english, cyrillic]
            let recognizedLanguages = languages.compactMap { $0 }
            if !recognizedLanguages.isEmpty { request.recognitionLanguages = recognizedLanguages }
            try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
            try Task.checkCancellation()
            return FoodNutritionLabel.read(rows: rows(from: request.results ?? []))
        }
        return try await withTaskCancellationHandler {
            try await worker.value
        } onCancel: {
            worker.cancel()
        }
    }

    private struct Line {
        let box: CGRect
        let text: String
    }

    private static func rows(from observations: [VNRecognizedTextObservation]) -> [String] {
        let lines = observations.compactMap { item in
            item.topCandidates(1).first.map { Line(box: item.boundingBox, text: $0.string) }
        }.sorted { $0.box.midY > $1.box.midY }
        var grouped: [[Line]] = []
        for line in lines {
            if let previous = grouped.last?.first,
               abs(previous.box.midY - line.box.midY) <= min(previous.box.height, line.box.height) * 0.6 {
                grouped[grouped.count - 1].append(line)
            } else {
                grouped.append([line])
            }
        }
        return grouped.map { $0.sorted { $0.box.minX < $1.box.minX }.map(\.text).joined(separator: " | ") }
    }
}
