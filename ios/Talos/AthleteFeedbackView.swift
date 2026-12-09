import SwiftUI
import TalosCore

func feedbackText(_ key: LocalizedStringKey) -> Text { Text(key, tableName: "Feedback") }

@MainActor
struct AthleteFeedbackView: View {
    @Environment(ClubAccount.self) private var account

    var body: some View {
        Group {
            if let session = account.session, session.user.role == "athlete" {
                FeedbackThread(session: session, owner: account.sessionID).id(account.sessionID)
            } else {
                feedbackText("feedback.athleteRequired")
            }
        }
        .navigationTitle(feedbackText("feedback.title"))
        .navigationBarTitleDisplayMode(.inline)
        .privacySensitive()
    }
}

@MainActor
private struct FeedbackThread: View {
    let session: ClubSession
    let owner: UUID
    @Environment(ClubAccount.self) private var account
    @Environment(\.scenePhase) private var scenePhase
    @State private var offset = 0
    @State private var rows: [AthleteComment]?
    @State private var failed = false
    @State private var revision = 0
    @State private var draft = ""
    @State private var sending: Task<Void, Never>?
    @State private var sendError: LocalizedStringKey?
    @FocusState private var composing: Bool

    var body: some View {
        List {
            Section {
                TextField(text: $draft, axis: .vertical) { feedbackText("feedback.reply") }
                    .lineLimit(2...8)
                    .focused($composing)
                    .accessibilityIdentifier("athlete-feedback-draft")
                if draft.trimmingCharacters(in: .whitespacesAndNewlines).unicodeScalars.count > 1000 {
                    feedbackText("feedback.tooLong")
                }
                if let sendError { feedbackText(sendError) }
                Button(action: send) { feedbackText("feedback.send") }
                    .disabled(sending != nil || AthleteComment.replyText(draft) == nil)
                    .accessibilityIdentifier("athlete-feedback-send")
            }
            if failed {
                Section {
                    feedbackText("feedback.failed")
                    Button { reload(offset) } label: { feedbackText("feedback.retry") }
                }
            } else if let rows {
                if rows.isEmpty { feedbackText("feedback.empty") }
                ForEach(rows) { comment in
                    VStack(alignment: .leading, spacing: 5) {
                        Text(verbatim: comment.authorName).font(.headline)
                        switch comment.authorRole {
                        case "coach": feedbackText("feedback.coach")
                        case "admin": feedbackText("feedback.admin")
                        case "athlete": feedbackText("feedback.athlete")
                        default: Text(verbatim: comment.authorRole)
                        }
                        if let date = comment.date {
                            Text(date.formatted(date: .abbreviated, time: .shortened)).foregroundStyle(.secondary)
                        }
                        if let id = comment.jumpId { feedbackText("feedback.jump \(id)") }
                        if let id = comment.sessionId { feedbackText("feedback.session \(id)") }
                        Text(verbatim: comment.body)
                    }
                    .accessibilityElement(children: .combine)
                    .task(id: revision) {
                        guard offset == 0, comment.id == rows.first?.id, scenePhase == .active,
                              account.sessionID == owner else { return }
                        guard (try? await ClubAPI(server: session.server).markFeedbackRead(session: session)) != nil,
                              account.sessionID == owner else { return }
                        TodayOfflineCache.snapshot.invalidate(for: session)
                    }
                }
                if rows.count == AthleteComment.pageSize {
                    Button { reload(offset + AthleteComment.pageSize) } label: { feedbackText("feedback.older") }
                }
            } else {
                ProgressView()
            }
            if offset > 0 { Button { reload(0) } label: { feedbackText("feedback.newest") } }
        }
        .toolbar {
            Button { reload(offset) } label: { Image(systemName: "arrow.clockwise") }
                .accessibilityLabel(feedbackText("feedback.refresh"))
        }
        .task(id: revision) { await load(page: offset, version: revision) }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { reload(offset) }
        }
        .onDisappear {
            sending?.cancel()
            sending = nil
        }
    }

    private func reload(_ page: Int) {
        rows = nil
        failed = false
        offset = page
        revision += 1
    }

    private func load(page: Int, version: Int) async {
        guard scenePhase == .active, owner == account.sessionID else { return }
        let api = ClubAPI(server: session.server)
        do {
            let result = try await api.feedback(session: session, offset: page)
            try Task.checkCancellation()
            guard owner == account.sessionID, scenePhase == .active, version == revision else { return }
            rows = result
        } catch {
            if !Task.isCancelled, owner == account.sessionID, version == revision { failed = true }
        }
    }

    private func send() {
        guard sending == nil, owner == account.sessionID, let text = AthleteComment.replyText(draft) else { return }
        composing = false
        sendError = nil
        sending = Task {
            defer { sending = nil }
            do {
                try await ClubAPI(server: session.server).replyToFeedback(text, session: session)
                guard !Task.isCancelled, owner == account.sessionID else { return }
                if AthleteComment.replyText(draft) == text { draft = "" }
                reload(0)
            } catch {
                guard !Task.isCancelled, owner == account.sessionID else { return }
                if error as? ClubError == .http(403) {
                    sendError = "feedback.consent"
                } else {
                    sendError = "feedback.sendFailed"
                }
            }
        }
    }
}
