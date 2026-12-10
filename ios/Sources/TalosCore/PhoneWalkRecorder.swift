import Foundation
#if os(iOS)
import Observation
#endif

@MainActor
public protocol PhoneStepCounter {
    var access: PhoneStepAccess { get }
    func watch(from: Date, receive: @escaping @MainActor (PhoneWalk.Reading) -> Void)
    func stop()
    func history(_ interval: DateInterval, receive: @escaping @MainActor (PhoneWalk.Reading) -> Void)
}

public enum PhoneStepAccess {
    case available, request, denied, unavailable

    public var blocked: PhoneWalk.Reading? {
        switch self {
        case .unavailable: .unavailable
        case .denied: .denied
        case .available, .request: nil
        }
    }
}

#if os(iOS)
@Observable
#endif
@MainActor
public final class PhoneWalkRecorder {
    public struct Result: Codable {
        public let walk: PhoneWalk
        public let reading: PhoneWalk.Reading
    }

    public struct Record: Codable {
        public var active: PhoneWalk?
        public var last: Result?
    }

    private let counter: PhoneStepCounter
    private let defaults: UserDefaults
    private let clock: () -> Date
    private let file: @MainActor (String?) throws -> URL
    // An opaque ID prevents reading across a profile switch even if sealing the file failed.
    private let liveKey = "phoneWalk.currentInterval"
    public private(set) var owner: String?
    public private(set) var sessionID: UUID?
    public private(set) var record = Record()
    public private(set) var access = PhoneStepAccess.unavailable
    public private(set) var liveReading = PhoneWalk.Reading.noReading
    public private(set) var diskError = false
    public private(set) var finishing = false
    private var watchID: UUID?

    public init(counter: PhoneStepCounter, defaults: UserDefaults = .standard, clock: @escaping () -> Date = Date.init,
                file: @escaping @MainActor (String?) throws -> URL) {
        self.counter = counter
        self.defaults = defaults
        self.clock = clock
        self.file = file
    }

    public func select(owner newOwner: String?, session id: UUID) {
        guard sessionID != id else { return }
        stopWatching()
        if sessionID != nil, owner != newOwner {
            if let active = record.active, active.end == nil, isLive(active) {
                var next = record
                next.active?.end = clock()
                _ = save(next)
            }
            defaults.removeObject(forKey: liveKey)
        }
        owner = newOwner
        sessionID = id
        finishing = false
        record = Record()
        reload()
    }

    public func reload() {
        access = counter.access
        do {
            record = try JSONDecoder().decode(Record.self, from: Data(contentsOf: file(owner)))
            diskError = false
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile {
            record = Record()
            diskError = false
        } catch { diskError = true }
    }

    public func isLive(_ walk: PhoneWalk) -> Bool {
        walk.end == nil && defaults.string(forKey: liveKey) == walk.id.uuidString
    }

    public func start() {
        access = counter.access
        guard sessionID != nil, !diskError, record.active == nil, access.blocked == nil else { return }
        var next = record
        let walk = PhoneWalk(start: clock())
        next.active = walk
        guard save(next) else { return }
        defaults.set(walk.id.uuidString, forKey: liveKey)
        watch()
    }

    public func watch() {
        stopWatching()
        access = counter.access
        guard !diskError, let walk = record.active, isLive(walk), !finishing else { return }
        if let blocked = access.blocked { liveReading = blocked; return }
        guard walk.hasHistory(at: clock()) else { return }
        let id = UUID()
        watchID = id
        counter.watch(from: walk.start) { [weak self] reading in
            guard let self, self.watchID == id else { return }
            self.access = self.counter.access
            self.liveReading = self.access.blocked ?? reading
        }
    }

    public func stopWatching() {
        if watchID != nil {
            watchID = nil
            counter.stop()
        }
        liveReading = .noReading
    }

    public func finish() {
        guard !diskError, !finishing, var walk = record.active else { return }
        stopWatching()
        let now = clock()
        let valid = walk.end != nil || isLive(walk)
        if walk.end == nil {
            walk.end = now
            var next = record
            next.active = walk
            // Never persist a queryable end for an interval whose owner boundary was lost.
            if !valid { complete(walk, reading: .noReading); return }
            guard save(next) else { return }
        }
        releaseToken(for: walk)
        access = counter.access
        if let blocked = access.blocked { complete(walk, reading: blocked); return }
        guard let interval = walk.historyInterval(at: now) else {
            complete(walk, reading: .noReading)
            return
        }
        finishing = true
        let session = sessionID
        counter.history(interval) { [weak self] reading in
            guard let self, self.sessionID == session, self.record.active?.id == walk.id else { return }
            self.access = self.counter.access
            self.complete(walk, reading: self.access.blocked ?? reading)
        }
    }

    private func complete(_ walk: PhoneWalk, reading: PhoneWalk.Reading) {
        var next = record
        next.active = nil
        next.last = Result(walk: walk, reading: reading)
        finishing = false
        _ = save(next)
    }

    public func cancel() {
        guard !diskError, let walk = record.active else { return }
        var next = record
        next.active = nil
        guard save(next) else { return }
        releaseToken(for: walk)
        finishing = false
        stopWatching()
    }

    public func erase(owner target: String?) -> Bool {
        do { try FileManager.default.removeItem(at: file(target)) }
        catch let error as CocoaError where error.code == .fileNoSuchFile { /* Already absent. */ }
        catch { return false }
        if target == owner {
            if let active = record.active { releaseToken(for: active) }
            stopWatching()
            record = Record()
            finishing = false
            diskError = false
        }
        return true
    }

    private func releaseToken(for walk: PhoneWalk) {
        if defaults.string(forKey: liveKey) == walk.id.uuidString { defaults.removeObject(forKey: liveKey) }
    }

    private func save(_ next: Record) -> Bool {
        do {
            try JSONEncoder().encode(next).write(to: file(owner), options: [.atomic, .completeFileProtection])
            record = next
            diskError = false
            return true
        } catch { diskError = true; return false }
    }
}
