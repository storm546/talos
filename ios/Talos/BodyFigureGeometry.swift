import CoreGraphics
import Foundation
import SwiftUI

/// The muscle regions and silhouette of one body view, decoded from the bundled SVG path data
/// shared with Android (`body/<sex>-<side>.json`). Paths are in the file's own coordinate space.
struct BodyFigureGeometry {
    struct Region {
        let slug: String
        let path: Path
    }

    let regions: [Region]
    let outline: Path?
    let bounds: CGRect

    private static let cache = NSCache<NSString, Box>()
    private static let lock = NSLock()
    private final class Box { let value: BodyFigureGeometry?; init(_ value: BodyFigureGeometry?) { self.value = value } }

    /// Nil when the resource is missing or no region parses to a finite, non-empty drawing.
    static func load(female: Bool, back: Bool) -> BodyFigureGeometry? {
        let name = "\(female ? "female" : "male")-\(back ? "back" : "front")"
        lock.lock(); defer { lock.unlock() }
        if let hit = cache.object(forKey: name as NSString) { return hit.value }
        let loaded = Bundle.main.url(forResource: name, withExtension: "json")
            .flatMap { try? Data(contentsOf: $0) }
            .flatMap(decode)
        cache.setObject(Box(loaded), forKey: name as NSString)
        return loaded
    }

    private struct File: Decodable {
        struct Part: Decodable { let slug: String; let paths: [String] }
        let outline: String?
        let parts: [Part]
    }

    static func decode(_ data: Data) -> BodyFigureGeometry? {
        guard let file = try? JSONDecoder().decode(File.self, from: data) else { return nil }
        // A part or path that cannot be read is left out rather than losing the figure.
        let regions: [Region] = file.parts.compactMap { part in
            var combined = Path()
            var any = false
            for text in part.paths {
                guard let path = parse(text) else { continue }
                combined.addPath(path)
                any = true
            }
            return any ? Region(slug: part.slug, path: combined) : nil
        }
        guard !regions.isEmpty else { return nil }
        let bounds = regions.reduce(CGRect.null) { $0.union($1.path.boundingRect) }
        guard isDrawable(bounds) else { return nil }
        return BodyFigureGeometry(regions: regions, outline: file.outline.flatMap(parse), bounds: bounds)
    }

    private static func isDrawable(_ rect: CGRect) -> Bool {
        !rect.isNull && !rect.isInfinite && rect.width > 0 && rect.height > 0
            && [rect.minX, rect.minY, rect.maxX, rect.maxY].allSatisfy { $0.isFinite && abs($0) < 100_000 }
    }

    /// Absolute M, L, H, V, C, Q and Z only. Numbers may be packed ("1.5-2", "0.5.5") and a command
    /// may repeat its arguments. Nil on any other command, a short argument group, or a bad number.
    static func parse(_ text: String) -> Path? {
        let chars = Array(text.utf8)
        var i = 0
        var path = Path()
        var current = CGPoint.zero
        var start = CGPoint.zero
        var command: UInt8 = 0
        var drawn = false

        func skipSeparators() { while i < chars.count, chars[i] == 32 || chars[i] == 44 || (9...13).contains(chars[i]) { i += 1 } }
        func startsNumber() -> Bool {
            guard i < chars.count else { return false }
            let c = chars[i]
            return (48...57).contains(c) || c == 45 || c == 43 || c == 46
        }
        func number() -> Double? {
            skipSeparators()
            let from = i
            if i < chars.count, chars[i] == 45 || chars[i] == 43 { i += 1 }
            var digits = 0
            while i < chars.count, (48...57).contains(chars[i]) { i += 1; digits += 1 }
            if i < chars.count, chars[i] == 46 {
                i += 1
                while i < chars.count, (48...57).contains(chars[i]) { i += 1; digits += 1 }
            }
            guard digits > 0, let value = Double(String(decoding: chars[from..<i], as: UTF8.self)), value.isFinite else { return nil }
            return value
        }
        func numbers(_ count: Int) -> [Double]? {
            var out: [Double] = []
            for _ in 0..<count { guard let v = number() else { return nil }; out.append(v) }
            return out
        }

        while true {
            skipSeparators()
            guard i < chars.count else { break }
            if (65...90).contains(chars[i]) || (97...122).contains(chars[i]) {
                command = chars[i]
                i += 1
                if command == 90 { // Z
                    guard drawn else { return nil }
                    path.closeSubpath(); current = start
                    continue
                }
            } else if !startsNumber() || command == 0 || command == 90 {
                return nil
            }
            switch command {
            case 77: // M, further pairs are implicit lines
                guard let v = numbers(2) else { return nil }
                current = CGPoint(x: v[0], y: v[1]); start = current
                path.move(to: current)
                command = 76
            case 76:
                guard !path.isEmpty, let v = numbers(2) else { return nil }
                current = CGPoint(x: v[0], y: v[1]); path.addLine(to: current); drawn = true
            case 72:
                guard !path.isEmpty, let v = numbers(1) else { return nil }
                current.x = v[0]; path.addLine(to: current); drawn = true
            case 86:
                guard !path.isEmpty, let v = numbers(1) else { return nil }
                current.y = v[0]; path.addLine(to: current); drawn = true
            case 67:
                guard !path.isEmpty, let v = numbers(6) else { return nil }
                current = CGPoint(x: v[4], y: v[5])
                path.addCurve(to: current, control1: CGPoint(x: v[0], y: v[1]), control2: CGPoint(x: v[2], y: v[3])); drawn = true
            case 81:
                guard !path.isEmpty, let v = numbers(4) else { return nil }
                current = CGPoint(x: v[2], y: v[3])
                path.addQuadCurve(to: current, control: CGPoint(x: v[0], y: v[1])); drawn = true
            default:
                return nil
            }
        }
        return drawn ? path : nil
    }
}
