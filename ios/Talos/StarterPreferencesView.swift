import SwiftUI
import TalosCore

private func prefsText(_ key: LocalizedStringKey) -> Text { Text(key, tableName: "StarterPreferences") }

/// Local Get started form. Nothing leaves the phone; the owner only picks which saved bucket is used.
struct StarterPreferencesView: View {
    @Environment(ClubAccount.self) private var account
    @State private var draft = StarterPreferences()
    @State private var query = ""
    @State private var confirmingClear = false
    @State private var saved = false

    /// Set by a future club lane that reports the athlete is a minor; it overrides the chosen age.
    private let clubMinor: Bool

    init(clubMinor: Bool = false) { self.clubMinor = clubMinor }

    private var owner: String? { account.session?.owner }

    private var shownTopics: [StarterTopic] {
        let term = query.trimmingCharacters(in: .whitespaces)
        guard !term.isEmpty else { return StarterTopic.allCases }
        return StarterTopic.allCases.filter {
            String(localized: String.LocalizationValue("prefs.topic.\($0.rawValue)"), table: "StarterPreferences")
                .localizedCaseInsensitiveContains(term)
        }
    }

    var body: some View {
        Form {
            Section { prefsText("prefs.intro") }
            Section {
                Picker(selection: $draft.age) {
                    ForEach(StarterPreferences.AgeBand.allCases, id: \.self) { band in
                        prefsText(LocalizedStringKey("prefs.age.\(band.rawValue)")).tag(band)
                    }
                } label: { prefsText("prefs.age") }
                .disabled(clubMinor)
                if clubMinor { prefsText("prefs.age.club") }
            }
            Section {
                Toggle(isOn: $draft.movementPlan) { prefsText("prefs.movement") }
                Toggle(isOn: $draft.foodPlan) { prefsText("prefs.food") }
                Toggle(isOn: $draft.simpleToday) { prefsText("prefs.simpleToday") }
            }
            Section {
                ForEach(shownTopics) { topic in
                    Toggle(isOn: binding(topic)) { starterTopicText(topic) }
                }
            } header: { prefsText("prefs.topics") }
            if draft.movementPlan && draft.topics.contains(where: { StarterGuidanceView.hasGuidance($0, movement: true) }) {
                Section { StarterGuidanceView(topics: draft.topics, movement: true) } header: { prefsText("prefs.movement") }
            }
            if draft.foodPlan && draft.topics.contains(where: { StarterGuidanceView.hasGuidance($0, movement: false) }) {
                Section { StarterGuidanceView(topics: draft.topics, movement: false) } header: { prefsText("prefs.food") }
            }
            Section {
                Button { save() } label: { prefsText("prefs.save") }
                    .accessibilityIdentifier("starter-preferences-save")
                if saved { prefsText("prefs.saved") }
                Button(role: .destructive) { confirmingClear = true } label: { prefsText("prefs.clear") }
                    .accessibilityIdentifier("starter-preferences-clear")
            }
        }
        .navigationTitle(Text("prefs.title", tableName: "StarterPreferences"))
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always),
                    prompt: Text("prefs.search", tableName: "StarterPreferences"))
        .confirmationDialog(Text("prefs.clear.title", tableName: "StarterPreferences"),
                            isPresented: $confirmingClear, titleVisibility: .visible) {
            Button(role: .destructive) { clear() } label: { prefsText("prefs.clear.confirm") }
            Button(role: .cancel) {} label: { prefsText("prefs.cancel") }
        } message: { prefsText("prefs.clear.message") }
        .onAppear(perform: reload)
        .onChange(of: owner) { reload() }
        .onChange(of: clubMinor) { applyClub() }
    }

    private func binding(_ topic: StarterTopic) -> Binding<Bool> {
        Binding(get: { draft.topics.contains(topic) },
                set: { if $0 { draft.topics.insert(topic) } else { draft.topics.remove(topic) } })
    }

    private func applyClub() { if clubMinor { draft.age = .minor } }

    private func reload() {
        draft = StarterPreferencesStore.load(owner: owner)
        applyClub()
        saved = false
    }

    private func save() {
        applyClub()
        draft.done = true
        saved = StarterPreferencesStore.save(draft, owner: owner)
    }

    private func clear() {
        guard StarterPreferencesStore.clear(owner: owner) else { return }
        draft = StarterPreferences()
        applyClub()
        saved = false
    }
}
