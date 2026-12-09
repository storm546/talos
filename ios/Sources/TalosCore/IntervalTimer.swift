import Foundation

public struct IntervalPlan: Equatable, Sendable {
    public enum Mode: String, Codable, CaseIterable, Sendable {
        case intervals, tabata, emom, amrap, stopwatch, rest
    }

    public struct Phase: Equatable, Sendable {
        public enum Kind: Equatable, Sendable { case ready, work, rest }

        public let kind: Kind
        public let seconds: Int
        public let round: Int
        public let rounds: Int
    }

    public let mode: Mode
    public let phases: [Phase]

    public var seconds: Int { phases.reduce(0) { $0 + $1.seconds } }

    public init(mode: Mode, work: Int = 40, rest: Int = 20, rounds: Int = 8, minutes: Int? = nil) {
        self.mode = mode
        switch mode {
        case .intervals:
            phases = Self.blocks(work: Self.bounded(work, 1...3_600), rest: Self.bounded(rest, 0...3_600),
                                 rounds: Self.bounded(rounds, 1...99))
        case .tabata:
            phases = Self.blocks(work: 20, rest: 10, rounds: 8)
        case .emom:
            phases = Self.blocks(work: 60, rest: 0, rounds: Self.bounded(minutes ?? 10, 1...120))
        case .amrap:
            phases = Self.blocks(work: 60 * Self.bounded(minutes ?? 12, 1...120), rest: 0, rounds: 1)
        case .stopwatch:
            phases = []
        case .rest:
            phases = [Phase(kind: .rest, seconds: Self.bounded(rest, 1...3_600), round: 1, rounds: 1)]
        }
    }

    private static func blocks(work: Int, rest: Int, rounds: Int) -> [Phase] {
        var result = [Phase(kind: .ready, seconds: 5, round: 1, rounds: rounds)]
        for round in 1...rounds {
            result.append(Phase(kind: .work, seconds: work, round: round, rounds: rounds))
            if rest > 0 && round < rounds {
                result.append(Phase(kind: .rest, seconds: rest, round: round, rounds: rounds))
            }
        }
        return result
    }

    private static func bounded(_ value: Int, _ range: ClosedRange<Int>) -> Int {
        min(max(range.lowerBound, value), range.upperBound)
    }
}

/// Deadlines advance from the preceding deadline so a late update does not stretch a plan.
public struct IntervalRun: Sendable {
    public enum Status: Equatable, Sendable { case running, paused, finished }

    public struct Cue: Sendable {
        public let phase: IntervalPlan.Phase?
        public let delay: Duration
    }

    public let plan: IntervalPlan
    public private(set) var status = Status.running
    public private(set) var index = 0
    public private(set) var completedWork = 0

    private var start: ContinuousClock.Instant
    private var deadline: ContinuousClock.Instant
    private var pause: ContinuousClock.Instant?
    private var finish: ContinuousClock.Instant?

    public init(plan: IntervalPlan, now: ContinuousClock.Instant) {
        self.plan = plan
        self.start = now
        deadline = now + .seconds(plan.phases.first?.seconds ?? 0)
    }

    public var phase: IntervalPlan.Phase? { plan.phases.indices.contains(index) ? plan.phases[index] : nil }

    public func elapsed(at now: ContinuousClock.Instant) -> Duration {
        max(.zero, start.duration(to: finish ?? pause ?? now))
    }

    /// Matches the Android check-in offer, rounding actual elapsed time to the nearest minute.
    public func checkInMinutes(at now: ContinuousClock.Instant) -> Int? {
        guard status == .finished, plan.mode != .rest else { return nil }
        let minutes = (elapsed(at: now).components.seconds + 30) / 60
        return (1...600).contains(minutes) ? Int(minutes) : nil
    }

    public func remaining(at now: ContinuousClock.Instant) -> Duration {
        guard status != .finished, phase != nil else { return .zero }
        return max(.zero, (pause ?? now).duration(to: deadline))
    }

    public func upcomingCues(at now: ContinuousClock.Instant) -> [Cue] {
        guard status == .running, phase != nil else { return [] }
        var next = deadline
        var cues: [Cue] = []
        for phase in plan.phases.dropFirst(index + 1) {
            if next > now { cues.append(Cue(phase: phase, delay: now.duration(to: next))) }
            next = next + .seconds(phase.seconds)
        }
        if next > now { cues.append(Cue(phase: nil, delay: now.duration(to: next))) }
        return cues
    }

    public mutating func update(at now: ContinuousClock.Instant) {
        guard status == .running else { return }
        while let phase, deadline <= now {
            if phase.kind == .work { completedWork += 1 }
            advance(after: deadline)
        }
    }

    public mutating func skip(at now: ContinuousClock.Instant) {
        guard status == .running, phase != nil else { return }
        if now >= deadline {
            update(at: now)
        } else {
            advance(after: now)
        }
    }

    public mutating func togglePause(at now: ContinuousClock.Instant) {
        switch status {
        case .running:
            update(at: now)
            if status == .running {
                pause = now
                status = .paused
            }
        case .paused:
            if let pause {
                let gap = max(.zero, pause.duration(to: now))
                start = start + gap
                deadline = deadline + gap
                self.pause = nil
                status = .running
            }
        case .finished:
            break
        }
    }

    public mutating func adjustRest(by seconds: Int, at now: ContinuousClock.Instant) {
        guard plan.mode == .rest, status != .finished else { return }
        update(at: now)
        guard status != .finished else { return }
        deadline = max((pause ?? now) + .seconds(1), deadline + .seconds(seconds))
    }

    public mutating func stop(at now: ContinuousClock.Instant) {
        update(at: now)
        if status != .finished { complete(at: pause ?? now) }
    }

    private mutating func advance(after date: ContinuousClock.Instant) {
        index += 1
        if let phase {
            deadline = date + .seconds(phase.seconds)
        } else {
            complete(at: date)
        }
    }

    private mutating func complete(at date: ContinuousClock.Instant) {
        finish = date
        pause = nil
        status = .finished
    }
}
