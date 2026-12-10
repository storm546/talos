import SwiftUI
import TalosCore
import UIKit

@MainActor
@Observable
final class AssistantChat {
    struct Turn: Identifiable {
        let id = UUID()
        let question: String
        let answer: String
    }

    var draft = ""
    var lastPrefill: String?
    var conversationID: String?
    var turns: [Turn] = []
    var proposal: ClubAssistant.Proposal?
    var usage: ClubAssistant.Usage?
    var busy = false
    var notice: LocalizedStringKey?

    func receive(_ result: ClubAssistant.Reply, question: String) {
        conversationID = result.conversationId
        turns.append(Turn(question: question, answer: ClubAssistant.displayReply(result.reply)))
        if turns.count > 20 { turns.removeFirst() }
        proposal = result.proposal
        if draft.trimmingCharacters(in: .whitespacesAndNewlines) == question { draft = "" }
    }
}

@MainActor
struct ClubAssistantView: View {
    var prepared: String? = nil

    @Environment(ClubAccount.self) private var account
    @Environment(\.locale) private var locale
    @FocusState private var editing: Bool
    @State private var preparedApplied = false

    private var chat: AssistantChat { account.assistant }
    private var language: String { locale.language.languageCode?.identifier == "bg" ? "bg" : "en" }

    var body: some View {
        @Bindable var conversation = chat
        ScrollViewReader { scroll in
            List {
                Section {
                    assistantText("assistant.intro")
                    if let usage = chat.usage {
                        if usage.remaining > 0 {
                            assistantText("assistant.quota \(usage.remaining) \(usage.limit)")
                                .font(.footnote).foregroundStyle(.secondary)
                        } else {
                            assistantText("assistant.quotaReset \(usage.nextSlotMinutes)")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                }

                if chat.turns.isEmpty, chat.proposal == nil, chat.draft.isEmpty, !chat.busy {
                    Section {
                        suggestion("assistant.promptPlan")
                        suggestion("assistant.promptToday")
                        suggestion("assistant.promptReadiness")
                    }
                }

                ForEach(chat.turns) { turn in
                    Section {
                        VStack(alignment: .leading, spacing: 4) {
                            assistantText("assistant.you").font(.caption).foregroundStyle(.secondary)
                            Text(verbatim: turn.question)
                        }
                        Text(verbatim: turn.answer).textSelection(.enabled)
                        Button {
                            UIPasteboard.general.setItems([["public.utf8-plain-text": turn.answer]],
                                                          options: [.localOnly: true])
                        } label: { assistantText("assistant.copy") }
                    }
                    .id(turn.id)
                }

                if let proposal = chat.proposal {
                    Section {
                        ForEach(Array(proposal.summaries.enumerated()), id: \.offset) { _, summary in
                            if let summary {
                                Text(verbatim: summary)
                                    .accessibilityIdentifier("assistant-action-summary")
                            } else {
                                assistantText("assistant.unknownAction")
                            }
                        }
                        if proposal.isReviewable {
                            Button { confirm(proposal) } label: { assistantText("assistant.confirm") }
                                .accessibilityIdentifier("assistant-confirm")
                        }
                        Button(role: .destructive) {
                            chat.proposal = nil
                            chat.notice = nil
                        } label: { assistantText("assistant.discard") }
                            .accessibilityIdentifier("assistant-discard")
                    } header: { assistantText("assistant.proposal") }
                    .disabled(chat.busy)
                } else {
                    Section {
                        TextField(String(localized: "assistant.message", table: "Assistant", locale: locale),
                                  text: $conversation.draft, axis: .vertical)
                        .lineLimit(2...5)
                        .focused($editing)
                        .accessibilityIdentifier("assistant-message")
                        Button(action: send) { assistantText("assistant.send") }
                            .disabled(chat.busy || chat.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                            .accessibilityIdentifier("assistant-send")
                    }
                }

                if chat.busy {
                    ProgressView { assistantText("assistant.working") }
                }
                if let notice = chat.notice {
                    assistantText(notice).accessibilityIdentifier("assistant-notice")
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: chat.turns.last?.id) { _, id in
                if let id { scroll.scrollTo(id, anchor: .top) }
            }
        }
        .navigationTitle(assistantText("assistant.title"))
        .navigationBarTitleDisplayMode(.inline)
        .privacySensitive()
        .task {
            if !preparedApplied {
                preparedApplied = true
                if let prepared, chat.draft.isEmpty || chat.draft == chat.lastPrefill {
                    chat.draft = prepared
                    chat.lastPrefill = prepared
                }
            }
            if let session = account.session {
                let id = account.sessionID
                await refreshUsage(ClubAPI(server: session.server), session: session, id: id, chat: chat)
            }
        }
    }

    private func suggestion(_ key: String) -> some View {
        Button {
            chat.draft = String(localized: String.LocalizationValue(key), table: "Assistant", locale: locale)
            chat.lastPrefill = chat.draft
            editing = true
        } label: { Text(LocalizedStringKey(key), tableName: "Assistant") }
    }

    private func send() {
        let question = chat.draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard chat.proposal == nil, !question.isEmpty else { return }
        guard question.unicodeScalars.count <= ClubAssistant.messageLimit else {
            chat.notice = "assistant.tooLong"
            return
        }
        editing = false
        run { api, session, chat in
            do {
                let reply = try await api.askAssistant(question, conversation: chat.conversationID,
                                                       language: language, session: session)
                chat.receive(reply, question: question)
            } catch ClubError.http(let status) where [404, 409].contains(status) && chat.conversationID != nil {
                chat.conversationID = nil
                chat.turns = []
                chat.notice = "assistant.conversationExpired"
            }
        }
    }

    private func confirm(_ proposal: ClubAssistant.Proposal) {
        guard chat.proposal?.proposalId == proposal.proposalId, proposal.isReviewable else { return }
        let id = account.sessionID
        run { api, session, chat in
            do {
                let count = try await api.confirmAssistantProposal(proposal, session: session)
                if account.sessionID == id { TodayOfflineCache.snapshot.invalidate(for: session) }
                chat.proposal = nil
                chat.notice = "assistant.applied \(count)"
            } catch ClubError.http(let status) where [404, 409].contains(status) {
                chat.proposal = nil
                chat.notice = "assistant.expired"
            }
        }
    }

    private func run(_ operation: @escaping @MainActor (ClubAPI, ClubSession, AssistantChat) async throws -> Void) {
        guard !chat.busy, let session = account.session else { return }
        let chat = chat
        chat.busy = true
        chat.notice = nil
        let id = account.sessionID
        let api = ClubAPI(server: session.server)
        Task {
            defer { chat.busy = false }
            do {
                try await operation(api, session, chat)
            } catch ClubError.http(401) {
                try? account.expire(id)
            } catch ClubError.http(403) {
                chat.notice = "assistant.restricted"
            } catch ClubError.http(429) {
                chat.notice = "assistant.rateLimit"
            } catch ClubError.http(503) {
                chat.notice = "assistant.unavailable"
            } catch {
                chat.notice = "assistant.requestFailed"
            }
            await refreshUsage(api, session: session, id: id, chat: chat)
        }
    }

    private func refreshUsage(_ api: ClubAPI, session: ClubSession, id: UUID, chat: AssistantChat) async {
        guard account.sessionID == id else { return }
        guard let usage = try? await api.assistantUsage(session: session), account.sessionID == id else { return }
        chat.usage = usage
    }
}

struct AssistantLink: View {
    let prompt: String.LocalizationValue?
    @Environment(\.locale) private var locale

    init(prompt: String.LocalizationValue? = nil) {
        self.prompt = prompt
    }

    var body: some View {
        NavigationLink {
            ClubAssistantView(prepared: prompt.map { String(localized: $0, table: "Assistant", locale: locale) })
        } label: {
            Label {
                assistantText(prompt == nil ? "assistant.title" : "assistant.ask")
            } icon: { Image(systemName: "bubble.left.and.text.bubble.right") }
        }
    }
}

func assistantText(_ key: LocalizedStringKey) -> Text {
    Text(key, tableName: "Assistant")
}
