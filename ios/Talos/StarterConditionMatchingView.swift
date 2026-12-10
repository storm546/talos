import SwiftUI
import TalosCore

private func matchText(_ key: LocalizedStringKey) -> Text { Text(key, tableName: "StarterPreferences") }

/// Club age answer tied to the session it was requested for. Nil until a verified response arrives.
struct StarterVerifiedAge: Equatable {
    let sessionID: UUID
    let minor: Bool
}

/// Opt-in topic suggestions from a typed note. The note is sent only after explicit confirmation of
/// that exact note, lives in view state only, and is cleared on dismissal, session change, scope change or leaving the form.
/// Suggestions change the unsaved local draft only; the user still taps Save.
struct StarterConditionMatchingView: View {
    private enum Phase: Equatable {
        case idle, loading, unavailable, empty, review, added
    }

    private static let noteLimit = 300

    @Environment(ClubAccount.self) private var account
    @Binding var draft: StarterPreferences
    @Binding var clubVerified: StarterVerifiedAge?
    let owner: String
    /// The form is editing the current session's draft.
    let canWrite: Bool

    @State private var note = ""
    /// Non-nil while the consent rows are shown; holds the exact note the user is agreeing to send.
    @State private var consentNote: String?
    @State private var phase = Phase.idle
    @State private var matches: [StarterTopic] = []
    @State private var picked: Set<StarterTopic> = []
    @State private var request: Task<Void, Never>?
    @State private var generation = 0
    @FocusState private var noteFocused: Bool

    /// Verified adult or older athlete, same signed-in session and owner, editing the current draft.
    /// Unknown age, unverified or stale club state, and non-athlete roles fail closed.
    private var eligible: Bool {
        canWrite
            && account.session?.owner == owner
            && account.session?.user.role == "athlete"
            && clubVerified?.sessionID == account.sessionID
            && clubVerified?.minor == false
            && (draft.age == .adult || draft.age == .older)
    }

    private var trimmedNote: String {
        note.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        // The modifiers sit on the always-present Group so they still fire when eligibility turns off.
        Group {
            if eligible {
                Section {
                    matchText("match.intro")
                    TextField(text: $note, axis: .vertical) { matchText("match.note") }
                        .lineLimit(2...5)
                        .privacySensitive()
                        .autocorrectionDisabled()
                        .focused($noteFocused)
                        .onChange(of: note) {
                            // The limit applies to the trimmed note, matching what is sent.
                            let trimmed = trimmedNote
                            if trimmed.unicodeScalars.count > Self.noteLimit {
                                note = String(String.UnicodeScalarView(trimmed.unicodeScalars.prefix(Self.noteLimit)))
                            }
                            // Clearing after a successful apply must keep the "added" message.
                            if !note.isEmpty || phase != .added { invalidate() }
                        }
                        .accessibilityIdentifier("starter-preferences-condition-note")
                    Button {
                        // Resign the note field so the keyboard never sits over the consent dialog.
                        noteFocused = false
                        consentNote = trimmedNote
                    } label: { matchText("match.find") }
                        .disabled(trimmedNote.isEmpty || phase == .loading)
                        .accessibilityIdentifier("starter-preferences-condition-find")
                    if consentNote != nil {
                        matchText("match.consent.title")
                        matchText("match.consent.message")
                        Button { startMatch() } label: { matchText("match.consent.send") }
                            .accessibilityIdentifier("starter-preferences-condition-consent-send")
                        // Cancel keeps the typed note so the user can edit or send it later.
                        Button { consentNote = nil } label: { matchText("prefs.cancel") }
                            .accessibilityIdentifier("starter-preferences-condition-consent-cancel")
                    }
                    status
                    Button(role: .cancel) { invalidate(clearNote: true) } label: { matchText("match.dismiss") }
                        .accessibilityIdentifier("starter-preferences-condition-dismiss")
                } header: {
                    matchText("match.title")
                }
            }
        }
        .onChange(of: eligible) {
            if !eligible { invalidate(clearNote: true) }
        }
        .onChange(of: account.sessionID) { invalidate(clearNote: true) }
        .onDisappear { invalidate(clearNote: true) }
    }

    @ViewBuilder
    private var status: some View {
        switch phase {
        case .idle:
            EmptyView()
        case .loading:
            ProgressView { matchText("match.loading") }
        case .unavailable:
            matchText("match.unavailable")
        case .empty:
            matchText("match.empty")
        case .review:
            matchText("match.review")
            ForEach(matches) { topic in
                Toggle(isOn: pickBinding(topic)) { starterTopicText(topic) }
                    .accessibilityIdentifier("starter-preferences-condition-suggestion-\(topic.rawValue)")
            }
            Button { applyPicked() } label: { matchText("match.apply") }
                .disabled(picked.isEmpty)
                .accessibilityIdentifier("starter-preferences-condition-apply")
        case .added:
            matchText("match.added")
        }
    }

    private func pickBinding(_ topic: StarterTopic) -> Binding<Bool> {
        Binding(get: { picked.contains(topic) },
                set: { if $0 { picked.insert(topic) } else { picked.remove(topic) } })
    }

    /// Sends only the note the user confirmed, and only while every eligibility check still holds.
    private func startMatch() {
        let confirmed = consentNote
        consentNote = nil
        guard eligible, let session = account.session, let text = confirmed,
              !text.isEmpty, text == trimmedNote else { return }
        let token = generation
        let sessionID = account.sessionID
        request?.cancel()
        phase = .loading
        matches = []
        picked = []
        request = Task {
            // Recheck right before the request begins; anything that changed since confirmation drops it.
            guard !Task.isCancelled, token == generation, sessionID == account.sessionID,
                  eligible, trimmedNote == text else { return }
            let result = try? await ClubAPI(server: session.server).starterConditionMatches(text, session: session)
            // Recheck cancellation, account, owner, age, scope and the note before showing anything.
            guard !Task.isCancelled, token == generation, sessionID == account.sessionID,
                  eligible, trimmedNote == text else { return }
            guard let result else {
                phase = .unavailable
                return
            }
            matches = StarterTopic.allCases.filter(Set(result).contains)
            phase = matches.isEmpty ? .empty : .review
        }
    }

    private func applyPicked() {
        // Recheck at action time; the draft changes only here and only after an explicit tap.
        guard eligible else {
            invalidate(clearNote: true)
            return
        }
        draft.topics.formUnion(picked)
        invalidate(clearNote: true)
        phase = .added
    }

    private func invalidate(clearNote: Bool = false) {
        generation += 1
        request?.cancel()
        request = nil
        consentNote = nil
        phase = .idle
        matches = []
        picked = []
        if clearNote { note = "" }
    }
}
