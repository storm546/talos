import Foundation
import TalosCore
import UIKit

/// Holds aggregates for an explicit scratch trial. The camera and analyser queues never store the input here.
final class DiagnosticTiming: @unchecked Sendable {
    private let lock = NSLock()
    private let started = DispatchTime.now()
    private let batteryStart: Double?
    private var decode: [Double] = []
    private var pose: [Double] = []
    private var skipped = 0
    private var liveFirst: Int64?
    private var liveLast: Int64?
    private var clipMilliseconds: Double?

    @MainActor init() {
        batteryStart = Self.batteryPercentage()
    }

    func recordClipDuration(_ duration: Double) {
        lock.withLock { clipMilliseconds = duration * 1_000 }
    }

    func recordDecode(since start: DispatchTime) {
        lock.withLock { decode.append(Self.milliseconds(since: start)) }
    }

    func recordPose(since start: DispatchTime, time: Int64? = nil) {
        lock.withLock {
            pose.append(Self.milliseconds(since: start))
            if let time {
                if liveFirst == nil { liveFirst = time }
                liveLast = time
            }
        }
    }

    func skipFrame() { lock.withLock { skipped += 1 } }

    @MainActor func summary(trial: PhoneDiagnosticTrial, kind: PhoneDiagnosticRun.Kind, outcome: PhoneDiagnosticRun.Outcome,
                 targetRate: Int?, observedRate: Double?, quality: Double?,
                 platform: String, appReps: Int?) -> PhoneDiagnosticRun {
        lock.withLock {
            let liveDuration = liveLast.flatMap { end in liveFirst.map { Double(end - $0) } }
            let thermal: String = switch ProcessInfo.processInfo.thermalState {
            case .nominal: "nominal"
            case .fair: "fair"
            case .serious: "serious"
            case .critical: "critical"
            @unknown default: "unknown"
            }
            return PhoneDiagnosticRun(trial: trial, kind: kind, outcome: outcome, targetRate: targetRate,
                observedRate: observedRate, quality: quality, clipMilliseconds: clipMilliseconds ?? liveDuration,
                elapsedMilliseconds: Self.milliseconds(since: started), decode: .init(decode), pose: .init(pose),
                skippedFrames: kind == .liveSquat ? skipped : nil, batteryStartPercent: batteryStart,
                batteryEndPercent: Self.batteryPercentage(), thermal: thermal, platform: platform,
                model: kind == .liveSquat ? "MediaPipe lite" : "MediaPipe heavy", appReps: appReps)
        }
    }

    private static func milliseconds(since start: DispatchTime) -> Double {
        Double(DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds) / 1_000_000
    }

    @MainActor private static func batteryPercentage() -> Double? {
        let device = UIDevice.current
        let enabled = device.isBatteryMonitoringEnabled
        if !enabled { device.isBatteryMonitoringEnabled = true }
        defer { if !enabled { device.isBatteryMonitoringEnabled = false } }
        let level = Double(device.batteryLevel)
        return (0...1).contains(level) ? level * 100 : nil
    }
}
