import Foundation
import TalosCore

/// Holds aggregates for an explicit scratch trial. The camera and analyser queues never store the input here.
final class DiagnosticTiming: @unchecked Sendable {
    private let lock = NSLock()
    private let started = DispatchTime.now()
    private var decode: [Double] = []
    private var pose: [Double] = []
    private var skipped = 0
    private var liveFirst: Int64?
    private var liveLast: Int64?
    private var clipMilliseconds: Double?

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

    func summary(trial: PhoneDiagnosticTrial, kind: PhoneDiagnosticRun.Kind, outcome: PhoneDiagnosticRun.Outcome,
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
                skippedFrames: kind == .liveSquat ? skipped : nil, thermal: thermal, platform: platform,
                model: kind == .liveSquat ? "MediaPipe lite" : "MediaPipe heavy", appReps: appReps)
        }
    }

    private static func milliseconds(since start: DispatchTime) -> Double {
        Double(DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds) / 1_000_000
    }
}
