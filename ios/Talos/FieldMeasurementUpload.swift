import SwiftUI
import TalosCore

@MainActor
private enum FieldMeasurementStore {
    static var sending = Set<UUID>()

    static func entries(for session: ClubSession) throws -> [FieldMeasurement] {
        let path = try file(for: session)
        do {
            return try JSONDecoder().decode([FieldMeasurement].self, from: Data(contentsOf: path))
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return []
        }
    }

    static func store(_ result: FieldMeasurement, for session: ClubSession) throws {
        let current = try entries(for: session)
        if current.contains(where: { $0.id == result.id }) { return }
        try write(current + [result], for: session)
    }

    static func remove(_ result: FieldMeasurement, for session: ClubSession) throws {
        let current = try entries(for: session)
        try write(current.filter { $0.id != result.id }, for: session)
    }

    private static func write(_ measurements: [FieldMeasurement], for session: ClubSession) throws {
        let path = try file(for: session)
        try JSONEncoder().encode(measurements).write(to: path, options: [.atomic, .completeFileProtection])
    }

    private static func file(for session: ClubSession) throws -> URL {
        guard session.user.role == "athlete", session.user.id > 0 else { throw ClubError.invalidResponse }
        return try StrengthWorkoutStore.protectedFile(in: "FieldTests", for: session)
    }
}

@MainActor
struct FieldMeasurementRows: View {
    let result: FieldMeasurement
    @Environment(\.locale) private var locale

    var body: some View {
        Section {
            if let ms = result.timeMs {
                let digits = result.tool == .reaction ? 3 : 2
                let seconds = (Double(ms) / 1_000).formatted(.number.precision(.fractionLength(digits)).locale(locale))
                fieldText("field.seconds \(seconds)").font(.title2.monospacedDigit())
            }
            if let precision = result.precisionMs, let fps = result.fps {
                fieldText("field.speed.precision \(number(precision)) \(number(fps))")
            }
            if let distance = result.distanceM { fieldText("field.speed.measuredDistance \(number(distance))") }
            if let start = result.start { fieldText(start == "cue" ? "field.speed.cue" : "field.speed.crossing") }
            if let test = result.test { fieldText(test == "505" ? "field.speed.505" : "field.speed.tTest") }
            if result.tool == .reaction || result.start == "cue" { fieldText("field.speed.cueAccuracy") }
            if let left = result.leftDeg { fieldText("field.leftAngle \(number(left))") }
            if let right = result.rightDeg { fieldText("field.rightAngle \(number(right))") }
            if let error = result.errorDeg, result.tool == .knee { fieldText("field.romError \(number(error))") }
            if let ms = result.stanceMs { fieldText("field.seconds \(number(Double(ms) / 1_000))") }
            if let leg = result.leg { fieldText(leg == "L" ? "field.leftLeg" : "field.rightLeg") }
            if let sway = result.swayPct { fieldText("field.sway \(number(sway))") }
            if let velocity = result.swayVelocityPct { fieldText("field.velocity \(number(velocity))") }
            if let floor = result.noiseFloorPct { fieldText("field.noise \(number(floor))") }
            if let reason = result.endedBy { fieldText(LocalizedStringKey("field.end." + reason)) }
            ForEach(result.warnings, id: \.self) { warning in
                fieldText(LocalizedStringKey("field.warning." + warning))
            }
        } header: { toolName(result.tool) }
    }

    private func number(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...1)).locale(locale))
    }
}

@MainActor
struct FieldMeasurementUpload: View {
    let result: FieldMeasurement
    let pending: Bool
    let didResolve: () -> Void

    @Environment(ClubAccount.self) private var account
    @State private var queued = false
    @State private var complete = false
    @State private var upload: Task<Void, Never>?
    @State private var notice: LocalizedStringKey?

    var body: some View {
        Group {
            if upload != nil {
                ProgressView { fieldText("field.sending") }
            } else if !complete {
                Button(action: save) { fieldText(pending || queued ? "field.retry" : "field.save") }
            }
            if let notice { fieldText(notice) }
        }
        .onDisappear { upload?.cancel() }
    }

    private func save() {
        guard upload == nil, !complete, let session = account.session, session.user.role == "athlete",
              !FieldMeasurementStore.sending.contains(result.id) else { return }
        let owner = account.sessionID
        notice = nil
        do {
            try FieldMeasurementStore.store(result, for: session)
            queued = true
        } catch {
            notice = "field.storageFailed"
            return
        }
        FieldMeasurementStore.sending.insert(result.id)
        upload = Task {
            defer { upload = nil; FieldMeasurementStore.sending.remove(result.id) }
            let api = ClubAPI(server: session.server)
            do {
                let erased: Bool
                do { try await api.saveFieldMeasurement(result, session: session); erased = false }
                catch ClubError.erasedClientID { erased = true }
                TodayOfflineCache.snapshot.invalidate(for: session)
                try FieldMeasurementStore.remove(result, for: session)
                guard !Task.isCancelled, account.sessionID == owner else { return }
                notice = erased ? "field.erased" : "field.saved"
                complete = true
                didResolve()
            } catch {
                guard !Task.isCancelled, account.sessionID == owner else { return }
                switch error as? ClubError {
                case .http(401): try? account.expire(owner)
                case .http(403): notice = "field.consent"
                case .http(422): notice = "field.rejected"
                default: notice = "field.pending"
                }
            }
        }
    }
}

@MainActor
struct PendingFieldMeasurementsView: View {
    @Environment(ClubAccount.self) private var account
    @State private var entries: [FieldMeasurement] = []
    @State private var owner: UUID?
    @State private var failed = false
    @State private var discard: FieldMeasurement?

    var body: some View {
        List {
            if account.sessionID == owner {
                if failed { fieldText("field.storageFailed") }
                if entries.isEmpty, !failed { fieldText("field.empty") }
                ForEach(entries) { result in
                    FieldMeasurementRows(result: result)
                    Section {
                        FieldMeasurementUpload(result: result, pending: true, didResolve: reload)
                        Button(role: .destructive) { discard = result } label: { fieldText("field.discard") }
                    }
                }
            }
        }
        .navigationTitle(fieldText("field.pendingTitle"))
        .navigationBarTitleDisplayMode(.inline)
        .privacySensitive()
        .task(id: account.sessionID) { reload() }
        .alert(fieldText("field.discardTitle"), isPresented: Binding(
            get: { discard != nil }, set: { if !$0 { discard = nil } }
        ), presenting: discard) { result in
            Button(role: .destructive) { remove(result) } label: { fieldText("field.discard") }
            Button("common.cancel", role: .cancel) {}
        }
    }

    private func reload() {
        owner = account.sessionID
        entries = []
        guard let session = account.session, session.user.role == "athlete" else { return }
        do { entries = try FieldMeasurementStore.entries(for: session); failed = false }
        catch { failed = true }
    }

    private func remove(_ result: FieldMeasurement) {
        guard owner == account.sessionID, let session = account.session else { return }
        guard !FieldMeasurementStore.sending.contains(result.id) else { failed = true; return }
        do { try FieldMeasurementStore.remove(result, for: session); reload() }
        catch { failed = true }
    }
}
