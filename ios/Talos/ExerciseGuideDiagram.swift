import SwiftUI
import TalosCore
import UIKit

// Talos's own two-pose exercise diagrams. Each pose lists head, shoulder, elbow,
// hand, hip, knee and ankle as x, y pairs on a 100 x 110 grid; lunge adds the
// rear knee and foot.
private let guidePoses: [String: [[CGFloat]]] = [
    "squat": [
        [51, 15, 50, 29, 61, 43, 74, 40, 48, 57, 48, 78, 49, 98],
        [62, 33, 54, 46, 67, 55, 81, 52, 33, 72, 59, 76, 49, 98]],
    "bridge": [
        [14, 86, 28, 90, 38, 96, 48, 97, 52, 91, 73, 72, 82, 98],
        [14, 86, 28, 90, 38, 96, 48, 97, 53, 70, 73, 69, 82, 98]],
    "pushup": [
        [23, 45, 28, 56, 27, 77, 29, 98, 56, 72, 75, 84, 89, 98],
        [15, 74, 24, 81, 41, 79, 29, 98, 56, 89, 75, 94, 89, 98]],
    "pullup": [
        [50, 41, 51, 53, 51, 33, 51, 12, 51, 76, 52, 88, 52, 98],
        [50, 10, 52, 23, 69, 35, 51, 12, 51, 52, 51, 73, 52, 91]],
    "curl": [
        [49, 17, 47, 31, 48, 50, 46, 66, 46, 58, 46, 79, 46, 98],
        [49, 17, 47, 31, 48, 50, 60, 33, 46, 58, 46, 79, 46, 98]],
    "plank": [
        [24, 55, 32, 63, 31, 97, 49, 97, 55, 75, 74, 86, 89, 98]],
    "rdl": [
        [49, 17, 48, 31, 51, 49, 55, 66, 46, 57, 49, 78, 46, 98],
        [72, 47, 63, 57, 64, 72, 62, 87, 32, 63, 48, 77, 46, 98]],
    "lunge": [
        [51, 15, 50, 29, 49, 44, 49, 57, 48, 56, 48, 78, 49, 98, 46, 78, 45, 98],
        [51, 37, 50, 51, 50, 67, 50, 79, 48, 72, 70, 74, 68, 98, 38, 96, 21, 95]],
]

private func adaptive(light: UInt32, dark: UInt32) -> Color {
    Color(UIColor { traits in
        let hex = traits.userInterfaceStyle == .dark ? dark : light
        return UIColor(red: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255,
                       blue: CGFloat(hex & 255) / 255, alpha: 1)
    })
}

private let paper = adaptive(light: 0xE7E5E0, dark: 0x121315)
private let ink = adaptive(light: 0x111111, dark: 0xECEAE4)
private let muted = adaptive(light: 0x4A4843, dark: 0xA3A19B)
private let accent = adaptive(light: 0x7A5A00, dark: 0xFFD400)

/// Start and finish poses side by side (a single pose for holds). Draws nothing
/// for an unrecognized kind. Hidden from VoiceOver; the written steps carry the movement.
struct ExerciseGuideDiagram: View {
    let kind: String

    var body: some View {
        if let poses = guidePoses[kind] {
            HStack(spacing: 8) {
                ForEach(poses.indices, id: \.self) { index in
                    Canvas { context, size in draw(&context, size: size, points: poses[index]) }
                        .frame(height: 124)
                        .frame(maxWidth: .infinity)
                        .background(paper, in: RoundedRectangle(cornerRadius: 12))
                }
            }
            .accessibilityHidden(true)
        }
    }

    private func draw(_ context: inout GraphicsContext, size: CGSize, points: [CGFloat]) {
        let factor = min(size.width / 112, size.height / 112)
        context.translateBy(x: (size.width - 100 * factor) / 2, y: (size.height - 110 * factor) / 2)
        context.scaleBy(x: factor, y: factor)

        func point(_ i: Int) -> CGPoint { CGPoint(x: points[2 * i], y: points[2 * i + 1]) }
        func line(_ a: CGPoint, _ b: CGPoint, _ colour: Color, _ width: CGFloat = 4) {
            var path = Path()
            path.move(to: a)
            path.addLine(to: b)
            context.stroke(path, with: .color(colour), style: StrokeStyle(lineWidth: width, lineCap: .round))
        }
        func link(_ i: Int, _ j: Int, _ colour: Color = ink) { line(point(i), point(j), colour) }

        line(CGPoint(x: 9, y: 102), CGPoint(x: 95, y: 102), muted, 1)
        if kind == "pullup" { line(CGPoint(x: 23, y: 12), CGPoint(x: 76, y: 12), muted, 3) }
        if points.count == 18 {
            link(4, 7, muted)
            link(7, 8, muted)
            let foot = point(8)
            line(CGPoint(x: foot.x - 5, y: foot.y + 3), foot, muted)
        }
        let drive = ["squat", "lunge", "bridge", "rdl"].contains(kind) ? accent : ink
        let upper = ["pushup", "pullup", "curl"].contains(kind) ? accent : ink
        link(1, 4, kind == "plank" ? accent : drive)
        link(1, 2, upper)
        link(2, 3, upper)
        link(4, 5, drive)
        link(5, 6, drive)
        if kind != "pullup" { line(point(6), CGPoint(x: point(6).x + 8, y: point(6).y), ink) }
        let head = point(0)
        context.fill(Path(ellipseIn: CGRect(x: head.x - 6, y: head.y - 6, width: 12, height: 12)), with: .color(ink))
        if kind == "curl" || kind == "rdl" {
            let hand = point(3)
            line(CGPoint(x: hand.x - 5, y: hand.y), CGPoint(x: hand.x + 5, y: hand.y), accent, 5)
        }
    }
}

/// Side view of a yoga pose, with the chair, support or wall it uses. Hidden from VoiceOver;
/// the written instructions carry the pose.
struct YogaFigure: View {
    let points: [Int]
    let prop: YogaProp

    var body: some View {
        Canvas { context, size in draw(&context, size: size) }
            .background(paper, in: RoundedRectangle(cornerRadius: 12))
            .accessibilityHidden(true)
    }

    private func draw(_ context: inout GraphicsContext, size: CGSize) {
        let factor = min(size.width / 112, size.height / 112)
        context.translateBy(x: (size.width - 100 * factor) / 2, y: (size.height - 110 * factor) / 2)
        context.scaleBy(x: factor, y: factor)

        func point(_ i: Int) -> CGPoint { CGPoint(x: points[2 * i], y: points[2 * i + 1]) }
        func line(_ a: CGPoint, _ b: CGPoint, _ colour: Color, _ width: CGFloat = 4) {
            var path = Path()
            path.move(to: a)
            path.addLine(to: b)
            context.stroke(path, with: .color(colour), style: StrokeStyle(lineWidth: width, lineCap: .round))
        }
        func prop(_ x: CGFloat, _ y: CGFloat, _ x2: CGFloat, _ y2: CGFloat) { line(CGPoint(x: x, y: y), CGPoint(x: x2, y: y2), muted, 3) }
        func link(_ i: Int, _ j: Int, _ colour: Color = ink) { line(point(i), point(j), colour) }

        line(CGPoint(x: 4, y: 102), CGPoint(x: 98, y: 102), muted, 1)
        switch self.prop {
        case .seat: prop(26, 74, 50, 74); prop(26, 40, 26, 102); prop(48, 74, 48, 102)
        case .support: prop(26, 44, 26, 102); prop(10, 72, 26, 72); prop(10, 72, 10, 102)
        case .wall: prop(78, 30, 78, 102)
        case .none, .lying: break
        }
        if points.count == 18 {
            link(4, 7, muted)
            link(7, 8, muted)
        }
        link(1, 4, accent)
        link(1, 2)
        link(2, 3)
        link(4, 5)
        link(5, 6)
        if self.prop != .lying && self.prop != .wall { line(point(6), CGPoint(x: point(6).x + 8, y: point(6).y), ink) }
        let head = point(0)
        context.stroke(Path(ellipseIn: CGRect(x: head.x - 6, y: head.y - 6, width: 12, height: 12)), with: .color(ink), lineWidth: 3)
    }
}
