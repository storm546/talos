@preconcurrency import CoreLocation
import Foundation
import Observation
import TalosCore

@MainActor
@Observable
final class OutdoorCardioRecorder: NSObject, CLLocationManagerDelegate {
    enum Access: Equatable { case request, ready, blocked, restricted, approximate }
    enum Signal { case waiting, weak, good(Double) }
    enum Notice { case disk, invalid, rejected, offline, saved, erased }

    private struct Recording {
        let started: ContinuousClock.Instant
        var track: OutdoorCardioTrack
        var lastFix: OutdoorCardioTrack.Fix?
        var unavailable = false
    }

    private struct Location: Sendable {
        let time: Date
        let latitude: Double
        let longitude: Double
        let accuracy: Double
    }

    static let shared = OutdoorCardioRecorder()

    private let manager = CLLocationManager()
    private let clock = ContinuousClock()
    private var recording: Recording?
    private var upload: Task<Void, Never>?
    private var owner = "guest"
    private(set) var sessionID: UUID?
    private(set) var access: Access = .request
    private(set) var result: OutdoorCardioResult?
    private(set) var route: [[OutdoorCardioTrack.Fix]] = []
    private(set) var notice: Notice?
    private(set) var isStored = false

    var isRecording: Bool { recording != nil }
    var isUploading: Bool { upload != nil }

    private override init() {
        super.init()
        manager.delegate = self
        manager.activityType = .fitness
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.pausesLocationUpdatesAutomatically = false
        manager.showsBackgroundLocationIndicator = true
        refreshAuthorization()
    }

    func selectSession(_ account: ClubAccount) {
        guard sessionID != account.sessionID else { return }
        if isRecording { stop() }
        upload?.cancel()
        sessionID = account.sessionID
        owner = account.session?.owner ?? "guest"
        route = []
        result = nil
        loadSavedResult()
    }

    func loadSavedResult() {
        notice = nil
        isStored = false
        do {
            let file = try StrengthWorkoutStore.protectedFile(in: "OutdoorCardio", owner: owner)
            let data = try Data(contentsOf: file)
            result = try JSONDecoder().decode(OutdoorCardioResult.self, from: data)
            isStored = true
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            result = nil
        } catch {
            notice = .disk
        }
    }

    func start(_ activity: OutdoorCardioActivity) {
        guard !isRecording, !isUploading else { return }
        refreshAuthorization()
        if access == .request {
            manager.requestWhenInUseAuthorization()
            return
        }
        guard access == .ready else { return }

        route = []
        notice = nil
        recording = Recording(started: clock.now, track: OutdoorCardioTrack(activity: activity))
        manager.allowsBackgroundLocationUpdates = true
        manager.startUpdatingLocation()
    }

    func stop() {
        guard let recording else { return }
        manager.stopUpdatingLocation()
        manager.allowsBackgroundLocationUpdates = false
        self.recording = nil
        route = recording.track.route
        result = OutdoorCardioResult(metrics: recording.track.metrics(at: elapsed(recording)))
        isStored = false
        storeResult()
    }

    func live() -> (OutdoorCardioTrack.Metrics, Int, Signal)? {
        guard let recording else { return nil }
        let now = elapsed(recording)
        let signal: Signal
        if recording.unavailable || (recording.lastFix == nil && now > 15) {
            signal = .weak
        } else if let fix = recording.lastFix {
            signal = fix.isAccurate && now - fix.elapsed <= 15 ? .good(fix.accuracy) : .weak
        } else {
            signal = .waiting
        }
        return (recording.track.metrics(at: now), Int(now), signal)
    }

    func retryGPS() {
        guard isRecording, access == .ready else { return }
        manager.stopUpdatingLocation()
        manager.startUpdatingLocation()
    }

    func storeResult() {
        guard let result else { return }
        do {
            let file = try StrengthWorkoutStore.protectedFile(in: "OutdoorCardio", owner: owner)
            try JSONEncoder().encode(result).write(to: file, options: [.atomic, .completeFileProtection])
            isStored = true
            notice = nil
        } catch {
            notice = .disk
        }
    }

    func send(_ account: ClubAccount) {
        guard !isUploading, isStored, let result, let session = account.session, session.user.role == "athlete",
              account.sessionID == sessionID, session.owner == owner else { return }
        do { _ = try result.uploadBody() } catch { notice = .invalid; return }

        let selected = account.sessionID
        let destinationOwner = owner
        notice = nil
        upload = Task {
            defer { upload = nil }
            var erased = false
            do {
                try await ClubAPI(server: session.server).saveOutdoorCardio(result, session: session)
            } catch ClubError.erasedClientID {
                erased = true
            } catch {
                guard selected == account.sessionID, !Task.isCancelled else { return }
                switch error as? ClubError {
                case .http(401): try? account.expire(selected)
                case .http(403), .http(422): notice = .rejected
                default: notice = .offline
                }
                return
            }
            TodayOfflineCache.snapshot.invalidate(for: session)
            do {
                try removeSavedResult(id: result.id, owner: destinationOwner)
            } catch {
                if selected == account.sessionID { notice = .disk }
                return
            }
            guard selected == account.sessionID, self.result?.id == result.id else { return }
            self.result = nil
            route = []
            isStored = false
            notice = erased ? .erased : .saved
        }
    }

    func discard() {
        guard !isUploading, let result else { return }
        do {
            if isStored { try removeSavedResult(id: result.id, owner: owner) }
            self.result = nil
            isStored = false
            route = []
            notice = nil
        } catch { notice = .disk }
    }

    private func removeSavedResult(id: UUID, owner: String) throws {
        let file = try StrengthWorkoutStore.protectedFile(in: "OutdoorCardio", owner: owner)
        do {
            let data = try Data(contentsOf: file)
            if try JSONDecoder().decode(OutdoorCardioResult.self, from: data).id == id {
                try FileManager.default.removeItem(at: file)
            }
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile {
            return
        }
    }

    private func refreshAuthorization() {
        switch manager.authorizationStatus {
        case .notDetermined: access = .request
        case .denied: access = .blocked
        case .restricted: access = .restricted
        case .authorizedAlways, .authorizedWhenInUse:
            access = manager.accuracyAuthorization == .fullAccuracy ? .ready : .approximate
        @unknown default: access = .restricted
        }
        if access != .ready, isRecording { stop() }
    }

    private func elapsed(_ recording: Recording) -> TimeInterval {
        let components = recording.started.duration(to: clock.now).components
        return Double(components.seconds) + Double(components.attoseconds) / 1e18
    }

    private func consume(_ locations: [Location]) {
        guard let started = recording else { return }
        let now = elapsed(started)
        let since = Date()
        for location in locations.sorted(by: { $0.time < $1.time }) {
            let age = since.timeIntervalSince(location.time)
            guard (-2...20).contains(age), now >= age else { continue }
            let fix = OutdoorCardioTrack.Fix(elapsed: now - max(age, 0), latitude: location.latitude,
                                           longitude: location.longitude, accuracy: location.accuracy)
            guard fix.elapsed >= (recording?.lastFix?.elapsed ?? 0) else { continue }
            recording?.lastFix = fix
            recording?.unavailable = false
            recording?.track.add(fix)
        }
        if now >= 86_400 { stop() }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor [weak self] in self?.refreshAuthorization() }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let samples = locations.map {
            Location(time: $0.timestamp, latitude: $0.coordinate.latitude,
                     longitude: $0.coordinate.longitude, accuracy: $0.horizontalAccuracy)
        }
        Task { @MainActor [weak self] in self?.consume(samples) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: any Error) {
        Task { @MainActor [weak self] in
            self?.refreshAuthorization()
            self?.recording?.unavailable = true
        }
    }
}
