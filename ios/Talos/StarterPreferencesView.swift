import SwiftUI
import TalosCore

private func prefsText(_ key: LocalizedStringKey) -> Text { Text(key, tableName: "StarterPreferences") }

/// Local Get started form. Nothing leaves the phone; the owner only picks which saved bucket is used.
struct StarterPreferencesView: View {
    @Environment(ClubAccount.self) private var account
    @Environment(\.locale) private var locale
    @State private var draft = StarterPreferences()
    @State private var draftSessionID: UUID?
    @State private var query = ""
    @State private var confirmingClear = false
    @State private var status: LocalizedStringKey?

    private let owner: String?
    /// nil until a verified club response for the current session arrives; gates the suggestion UI.
    @State private var clubVerified: StarterVerifiedAge?
    /// Session ID for which the server confirmed condition matching; nil keeps the note child hidden.
    @State private var conditionAvailableSessionID: UUID?

    /// Set only from a verified club response for the current session; true overrides the chosen age.
    private var clubMinor: Bool { clubVerified?.minor == true }

    init(owner: String?) {
        self.owner = owner
    }

    private var canWrite: Bool {
        draftSessionID == account.sessionID && owner == account.session?.owner
    }

    private var shownTopics: [StarterTopic] {
        let term = query.trimmingCharacters(in: .whitespaces)
        guard !term.isEmpty else { return StarterTopic.allCases }
        return StarterTopic.allCases.filter {
            let exactKey = "prefs.topic.\($0.rawValue)"
            return String(localized: String.LocalizationValue(exactKey), table: "StarterPreferences", locale: locale)
                .localizedCaseInsensitiveContains(term)
        }
    }

    var body: some View {
        Form {
            Section { prefsText("prefs.intro") }
            Section {
                if clubMinor {
                    // Club-verified minor: fixed, noninteractive row. A disabled Picker exposed raw keys to accessibility.
                    HStack {
                        prefsText("prefs.age")
                        Spacer()
                        Text(ageBandName(.minor))
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("starter-preferences-age")
                    prefsText("prefs.age.club")
                } else {
                    Picker(selection: $draft.age) {
                        ForEach(StarterPreferences.AgeBand.allCases, id: \.self) { band in
                            Text(ageBandName(band)).tag(band)
                        }
                    } label: { prefsText("prefs.age") }
                    .accessibilityIdentifier("starter-preferences-age-picker")
                }
            }
            Section {
                Toggle(isOn: $draft.movementPlan) { prefsText("prefs.movement") }
                Toggle(isOn: $draft.foodPlan) { prefsText("prefs.food") }
                Toggle(isOn: $draft.simpleToday) { prefsText("prefs.simpleToday") }
                    .accessibilityIdentifier("starter-preferences-simple-today")
            }
            Section {
                ForEach(shownTopics) { topic in
                    Toggle(isOn: binding(topic)) { starterTopicText(topic) }
                        .accessibilityIdentifier("starter-preferences-topic-\(topic.rawValue)")
                }
            } header: { prefsText("prefs.topics") }
            if let owner, conditionAvailableSessionID == account.sessionID, account.session?.owner == owner {
                StarterConditionMatchingView(draft: $draft, clubVerified: $clubVerified, owner: owner, canWrite: canWrite)
                    .id(account.sessionID)
                    .disabled(!canWrite)
            }
            if draft.movementPlan && draft.topics.contains(where: { StarterGuidanceView.hasGuidance($0, movement: true) }) {
                Section { StarterGuidanceView(topics: draft.topics, movement: true) } header: { prefsText("prefs.movement") }
            }
            if draft.foodPlan && draft.topics.contains(where: { StarterGuidanceView.hasGuidance($0, movement: false) }) {
                Section { StarterGuidanceView(topics: draft.topics, movement: false) } header: { prefsText("prefs.food") }
            }
            Section {
                Button { save() } label: { prefsText("prefs.save") }
                    .accessibilityIdentifier("starter-preferences-save")
                Button(role: .destructive) { confirmingClear = true } label: { prefsText("prefs.clear") }
                    .accessibilityIdentifier("starter-preferences-clear")
                if let status { prefsText(status) }
            }
            .disabled(!canWrite)
        }
        // Dragging the form lets the user dismiss the keyboard opened by the suggestion note.
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle(Text("prefs.title", tableName: "StarterPreferences"))
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always),
                    prompt: Text("prefs.search", tableName: "StarterPreferences"))
        .confirmationDialog(Text("prefs.clear.title", tableName: "StarterPreferences"),
                            isPresented: $confirmingClear, titleVisibility: .visible) {
            Button(role: .destructive) { clear() } label: { prefsText("prefs.clear.confirm") }
            Button(role: .cancel) {} label: { prefsText("prefs.cancel") }
        } message: { prefsText("prefs.clear.message") }
        .onAppear(perform: reload)
        .task(id: account.sessionID) { await loadClubAge() }
        .task(id: account.sessionID) { await loadConditionAvailability() }
        .onChange(of: clubMinor) { applyClub() }
        .onChange(of: draft) { status = nil }
    }

    private func binding(_ topic: StarterTopic) -> Binding<Bool> {
        Binding(get: { draft.topics.contains(topic) },
                set: { if $0 { draft.topics.insert(topic) } else { draft.topics.remove(topic) } })
    }

    private func ageBandName(_ band: StarterPreferences.AgeBand) -> String {
        // Build the exact key first: interpolating inside LocalizationValue would resolve to "prefs.age.%@".
        let exactKey = "prefs.age.\(band.rawValue)"
        return String(localized: String.LocalizationValue(exactKey), table: "StarterPreferences", locale: locale)
    }

    private func applyClub() { if clubMinor { draft.age = .minor } }

    private func loadClubAge() async {
        guard let session = account.session else {
            clubVerified = nil
            return
        }
        // Stale view for another owner: no request and no state change.
        guard owner == session.owner else { return }
        clubVerified = nil
        let sessionID = account.sessionID
        let verified = await ClubAPI(server: session.server).verifiedClubMinor(session: session)
        // Apply only to the session that asked, while its owner is still current and the task was not cancelled.
        guard !Task.isCancelled, sessionID == account.sessionID, account.session?.owner == session.owner else { return }
        clubVerified = verified.map { StarterVerifiedAge(sessionID: sessionID, minor: $0) }
    }

    /// Discovery only: a GET on the athlete-scoped route. The note is never sent here.
    private func loadConditionAvailability() async {
        conditionAvailableSessionID = nil
        guard let session = account.session, owner == session.owner else { return }
        let sessionID = account.sessionID
        let available = await ClubAPI(server: session.server).supportsStarterConditionMatching(session: session)
        guard available, !Task.isCancelled, sessionID == account.sessionID,
              account.session?.owner == session.owner else { return }
        conditionAvailableSessionID = sessionID
    }

    private func reload() {
        guard owner == account.session?.owner else { return }
        draft = StarterPreferencesStore.load(owner: owner)
        draftSessionID = account.sessionID
        applyClub()
        query = ""
        confirmingClear = false
        status = nil
    }

    private func save() {
        guard canWrite else { return }
        var value = draft
        if clubMinor { value.age = .minor }
        value.done = true
        status = StarterPreferencesStore.save(value, owner: owner) ? "prefs.saved" : "prefs.save.failed"
    }

    private func clear() {
        guard canWrite else { return }
        guard StarterPreferencesStore.clear(owner: owner) else {
            status = "prefs.clear.failed"
            return
        }
        draft = StarterPreferences()
        applyClub()
        query = ""
        status = nil
    }
}
