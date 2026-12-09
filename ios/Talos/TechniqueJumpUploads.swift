import SwiftUI
import TalosCore

@MainActor
struct TechniqueJumpUploadActions: View {
    enum Source {
        case result(Data, ClubTestSession?, onQueued: () -> Void)
        case pending(JumpSubmission, onResolved: () -> Void)
    }

    let source: Source
    @Environment(ClubAccount.self) private var account
    @State private var stored: JumpSubmission?
    @State private var upload: Task<Void, Never>?
    @State private var outcome: JumpUploadQueue.Outcome?
    @State private var notice: LocalizedStringKey?

    var body: some View {
        Group {
            if let outcome {
                switch outcome {
                case .saved: jumpUploadText("jumpUpload.saved")
                case .savedWithoutSession: jumpUploadText("jumpUpload.savedWithoutSession")
                case .erased: jumpUploadText("jumpUpload.erased")
                }
            } else if upload != nil {
                ProgressView { jumpUploadText("jumpUpload.sending") }
            } else {
                Button(action: save) { jumpUploadText(isPending ? "jumpUpload.retry" : "jumpUpload.save") }
                    .accessibilityIdentifier("technique-jump-save")
            }
            if let notice { jumpUploadText(notice).foregroundStyle(.secondary) }
        }
        .onDisappear { upload?.cancel() }
    }

    private var isPending: Bool {
        if case .pending = source { return true }
        return stored != nil
    }

    private func save() {
        guard upload == nil, let session = account.session, session.user.role == "athlete" else { return }
        let owner = account.sessionID
        let queue = JumpUploadQueue.technique
        let entry: JumpSubmission
        notice = nil
        do {
            switch source {
            case .pending(let item, _):
                entry = item
            case .result(let bytes, let clubSession, let onQueued):
                if let stored {
                    entry = stored
                } else {
                    entry = try JumpSubmission(techniqueMetricsJSON: bytes, clubSession: clubSession)
                    try queue.enqueue(entry, session: session)
                    stored = entry
                    onQueued()
                }
            }
        } catch {
            notice = "jumpUpload.storageFailed"
            return
        }

        upload = Task {
            defer { upload = nil }
            do {
                let result = try await queue.send(entry, for: session)
                guard !Task.isCancelled, account.sessionID == owner else { return }
                outcome = result
                if case .pending(_, let onResolved) = source { onResolved() }
            } catch {
                guard !Task.isCancelled, account.sessionID == owner else { return }
                switch error as? ClubError {
                case .http(401): try? account.expire(owner)
                case .http(403): notice = "jumpUpload.consent"
                case .http(422): notice = "jumpUpload.rejected"
                default: notice = "jumpUpload.pending"
                }
            }
        }
    }
}

@MainActor
struct PendingTechniqueJumpsView: View {
    @Environment(ClubAccount.self) private var account
    @Environment(\.locale) private var locale
    @State private var entries: [JumpSubmission] = []
    @State private var owner: UUID?
    @State private var notice: LocalizedStringKey?
    @State private var discard: JumpSubmission?

    var body: some View {
        List {
            if owner == account.sessionID {
                if let notice { jumpUploadText(notice).foregroundStyle(.secondary) }
                if entries.isEmpty, notice == nil { jumpUploadText("jumpUpload.empty") }
                ForEach(entries) { entry in
                    Section {
                        TechniqueJumpUploadActions(source: .pending(entry, onResolved: reload))
                        Button(role: .destructive) { discard = entry } label: { jumpUploadText("jumpUpload.discard") }
                    } header: {
                        let height = entry.heightCm.formatted(.number.precision(.fractionLength(0...1)).locale(locale))
                        let test: LocalizedStringKey = entry.techniqueTest == "drop_jump" ? "technique.dropJump" : "technique.cmj"
                        LabeledContent { athleteRecordText("records.cm \(height)") } label: { Text(test, tableName: "Technique") }
                    }
                }
            }
        }
        .navigationTitle(jumpUploadText("jumpUpload.title"))
        .navigationBarTitleDisplayMode(.inline)
        .privacySensitive()
        .task(id: account.sessionID) { reload() }
        .alert(jumpUploadText("jumpUpload.discardTitle"), isPresented: Binding(
            get: { discard != nil }, set: { if !$0 { discard = nil } }
        ), presenting: discard) { entry in
            Button(role: .destructive) { remove(entry) } label: { jumpUploadText("jumpUpload.discard") }
            Button("common.cancel", role: .cancel) {}
        }
    }

    private func reload() {
        owner = account.sessionID
        notice = nil
        entries = []
        guard let session = account.session, session.user.role == "athlete" else { return }
        do { entries = try JumpUploadQueue.technique.entries(for: session) }
        catch { notice = "jumpUpload.storageFailed" }
    }

    private func remove(_ entry: JumpSubmission) {
        guard owner == account.sessionID, let session = account.session else { return }
        do {
            try JumpUploadQueue.technique.discard(entry, for: session)
            reload()
        } catch {
            notice = "jumpUpload.removeFailed"
        }
    }
}

func jumpUploadText(_ key: LocalizedStringKey) -> Text { Text(key, tableName: "JumpUpload") }
