import Foundation

/// Guided starter workout progress: 5 min, 10 min or personal-plan session.
/// Mirrors the Android StarterWorkout state (active session, zero-based step,
/// done count, timer origin, last result and completed count).
public struct StarterWorkoutState: Codable, Equatable, Sendable {
    public enum Session: String, Codable, CaseIterable, Identifiable, Sendable {
        case short, long, ownPlan

        public var id: String { rawValue }

        /// Movement order; the personal plan is a single untracked block.
        public var movements: [Movement] {
            switch self {
            case .short: return [.march, .chair, .wall, .heels, .ease]
            case .long: return [.march, .chair, .wall, .heels, .chair, .wall, .heels, .ease]
            case .ownPlan: return [.ownPlan]
            }
        }

        public var stepCount: Int { movements.count }
    }

    public enum Movement: String, CaseIterable, Sendable {
        case march, chair, wall, heels, ease, ownPlan
    }

    public var session: Session?
    public var step: Int
    public var done: Int
    public var startedAt: Date?
    public var lastSession: Session?
    public var lastDone: Int
    public var completions: Int

    public var total: Int { session?.stepCount ?? 0 }

    public var movement: Movement? {
        guard let session, step >= 0, step < session.stepCount else { return nil }
        return session.movements[step]
    }

    public init() {
        step = 0
        done = 0
        lastDone = 0
        completions = 0
    }

    /// Begins a fresh session; the timer origin stays `now` until it ends.
    public mutating func start(_ session: Session, now: Date = Date()) {
        self.session = session
        step = 0
        done = 0
        startedAt = now
    }

    /// Marks the current movement done or skipped and moves on. `finish`
    /// ends the session early. Does nothing without an active session.
    public mutating func advance(done markDone: Bool, finish: Bool = false) {
        guard let session, step >= 0, step < session.stepCount else { return }
        let count = min(done, step) + (markDone ? 1 : 0)
        if finish || step + 1 == session.stepCount {
            lastSession = session
            lastDone = count
            if count == session.stepCount, completions < Int.max { completions += 1 }
            clearActive()
        } else {
            step += 1
            done = count
        }
    }

    /// Drops the active session. A partly finished session is kept as the
    /// last result, as when the session stops being offered.
    public mutating func resetActive() {
        if let session, step >= 1, step < session.stepCount {
            lastSession = session
            lastDone = min(max(done, 0), step)
        }
        clearActive()
    }

    private mutating func clearActive() {
        session = nil
        step = 0
        done = 0
        startedAt = nil
    }

    private enum CodingKeys: String, CodingKey {
        case session, step, done, startedAt, lastSession, lastDone, completions
    }

    /// Lenient decode: unknown or out-of-range stored values never throw.
    public init(from decoder: Decoder) throws {
        self.init()
        guard let c = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        let active = (try? c.decodeIfPresent(Session.self, forKey: .session)) ?? nil
        step = (try? c.decodeIfPresent(Int.self, forKey: .step)) ?? 0
        done = (try? c.decodeIfPresent(Int.self, forKey: .done)) ?? 0
        startedAt = (try? c.decodeIfPresent(Date.self, forKey: .startedAt)) ?? nil
        lastSession = (try? c.decodeIfPresent(Session.self, forKey: .lastSession)) ?? nil
        lastDone = (try? c.decodeIfPresent(Int.self, forKey: .lastDone)) ?? 0
        completions = max((try? c.decodeIfPresent(Int.self, forKey: .completions)) ?? 0, 0)
        if let active, step >= 0, step < active.stepCount {
            session = active
            done = min(max(done, 0), step)
        } else {
            session = active
            resetActive()
        }
        if let lastSession { lastDone = min(max(lastDone, 0), lastSession.stepCount) } else { lastDone = 0 }
    }
}
