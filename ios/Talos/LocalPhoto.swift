import CoreTransferable
import Foundation
import ImageIO
import UniformTypeIdentifiers

struct LocalPhoto: Transferable {
    enum Failure: Error { case unreadable }

    static let maximumImageBytes = 40 * 1_024 * 1_024
    let data: Data

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .image) { photo in
            let info = try photo.file.resourceValues(forKeys: [.fileSizeKey])
            guard let size = info.fileSize, size > 0, size <= maximumImageBytes else { throw Failure.unreadable }
            return LocalPhoto(data: try Data(contentsOf: photo.file))
        }
    }

    static func jpegForProgressPhoto(_ bytes: Data) throws -> Data {
        try jpeg(bytes, maxPixels: 1_600, quality: 0.88)
    }

    static func jpegForMealPhoto(_ bytes: Data) throws -> Data {
        let image = try jpeg(bytes, maxPixels: 1_600, quality: 0.82)
        if image.count <= 2 * 1_024 * 1_024 { return image }
        return try jpeg(bytes, maxPixels: 1_000, quality: 0.75)
    }

    private static func jpeg(_ bytes: Data, maxPixels: Int, quality: Double) throws -> Data {
        let options: [String: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways as String: true,
            kCGImageSourceCreateThumbnailWithTransform as String: true,
            kCGImageSourceThumbnailMaxPixelSize as String: maxPixels,
            kCGImageSourceShouldCache as String: false
        ]
        let buffer = NSMutableData()
        guard !bytes.isEmpty, bytes.count <= maximumImageBytes,
              let source = CGImageSourceCreateWithData(bytes as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
              let destination = CGImageDestinationCreateWithData(buffer as CFMutableData, UTType.jpeg.identifier as CFString, 1, nil) else {
            throw Failure.unreadable
        }
        // Encode the transformed pixels only. Source location and other metadata never enter the stored photo.
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality as String: quality] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw Failure.unreadable }
        return buffer as Data
    }
}
