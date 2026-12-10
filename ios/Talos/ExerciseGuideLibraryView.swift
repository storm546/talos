import SwiftUI
import TalosCore

private enum EquipmentPreset: String, CaseIterable, Identifiable {
    case any, home, bodyweight, gym, mine

    var id: Self { self }

    /// nil means every exercise qualifies. Matches the Android presets.
    var kit: Set<String>? {
        switch self {
        case .any: nil
        case .home: ["dumbbell", "pullup_bar"]
        case .bodyweight: []
        case .gym: [
            "dumbbell", "pullup_bar", "barbell", "rack", "bench", "machine", "cable", "dip_bars", "kettlebell",
            "smith", "band", "trap_bar", "ez_bar", "low_bar", "jump_rope", "rower", "assisted_station",
            "wearable_weights", "back_extension", "treadmill", "exercise_bike", "elliptical",
        ]
        case .mine: nil
        }
    }

    /// The kit to filter by; "mine" is whatever this owner explicitly saved, and filters nothing until then.
    func kit(owner: String?) -> Set<String>? {
        self == .mine ? GymEquipment.saved(owner: owner) : kit
    }

    var title: LocalizedStringKey {
        switch self {
        case .any: "guide.preset.any"
        case .home: "guide.preset.home"
        case .bodyweight: "guide.preset.bodyweight"
        case .gym: "guide.preset.gym"
        case .mine: "guide.preset.mine"
        }
    }
}

private let presetKey = "exerciseGuide.equipmentPreset"

struct ExerciseGuideLibraryView: View {
    @Environment(\.locale) private var locale
    @Environment(ClubAccount.self) private var account
    @AppStorage(presetKey) private var presetName = EquipmentPreset.any.rawValue
    @State private var store = ExerciseGuideStore.shared
    @State private var query = ""

    private var preset: EquipmentPreset { EquipmentPreset(rawValue: presetName) ?? .any }

    private var library: ExerciseGuideLibrary? { store.library }
    private var loadFailed: Bool { store.failed }

    private var shown: [ExerciseGuide] {
        guard let library else { return [] }
        let language = exerciseGuideLanguage(locale)
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return library.entries
            .filter { guide in
                preset.kit(owner: account.session?.owner).map { Set(guide.required).isSubset(of: $0) } ?? true
            }
            .filter { guide in
                needle.isEmpty || [guide.name, guide.nameEn].contains {
                    $0.range(of: needle, options: [.caseInsensitive, .diacriticInsensitive]) != nil
                }
            }
            .sorted { $0.title(language: language).localizedCaseInsensitiveCompare($1.title(language: language)) == .orderedAscending }
    }

    var body: some View {
        List {
            if let library {
                Section {
                    Picker(selection: $presetName) {
                        ForEach(EquipmentPreset.allCases) { Text($0.title, tableName: "ExerciseGuide").tag($0.rawValue) }
                    } label: { exerciseGuideText("guide.equipment") }
                    .accessibilityIdentifier("exercise-guide-equipment")
                    if preset == .mine {
                        if GymEquipment.saved(owner: account.session?.owner) == nil {
                            exerciseGuideText("guide.mine.unsaved").foregroundStyle(.secondary)
                        }
                        NavigationLink {
                            GymEquipmentView { presetName = EquipmentPreset.mine.rawValue }
                        } label: { exerciseGuideText("guide.mine.edit") }
                        .accessibilityIdentifier("exercise-guide-my-equipment")
                    }
                }
                let guides = shown
                if guides.isEmpty {
                    Section {
                        exerciseGuideText("guide.empty").foregroundStyle(.secondary)
                        if preset != .any {
                            Button { presetName = EquipmentPreset.any.rawValue } label: { exerciseGuideText("guide.showAll") }
                        }
                    }
                } else {
                    Section {
                        ForEach(guides) { guide in
                            NavigationLink {
                                ExerciseGuideDetail(guide: guide, library: library)
                            } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(verbatim: guide.title(language: exerciseGuideLanguage(locale)))
                                    Text(verbatim: equipmentSummary(guide.required))
                                        .font(.footnote).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            } else if loadFailed {
                exerciseGuideText("guide.loadFailed").foregroundStyle(.secondary)
            } else {
                ProgressView()
            }
        }
        .navigationTitle(exerciseGuideText("guide.title"))
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: exerciseGuideText("guide.search"))
        .task { await store.load() }
    }
}

/// One bundle load shared by the library and every guide link.
@MainActor @Observable
final class ExerciseGuideStore {
    static let shared = ExerciseGuideStore()

    private(set) var library: ExerciseGuideLibrary?
    private(set) var failed = false
    private var loading = false

    func load() async {
        guard library == nil, !loading else { return }
        loading = true
        defer { loading = false }
        let data = await Task.detached {
            Bundle.main.url(forResource: "exercise-guides", withExtension: "json").flatMap { try? Data(contentsOf: $0) }
        }.value
        if let data, let loaded = try? ExerciseGuideLibrary(data: data) {
            library = loaded
        } else {
            failed = true
        }
    }
}

/// Quiet link to the built-in guide for a stock exercise; nothing unless one of `names` is an exact guide name.
struct ExerciseGuideLink: View {
    let names: [String]

    @Environment(\.locale) private var locale
    @State private var store = ExerciseGuideStore.shared

    var body: some View {
        Group {
            if let library = store.library, let guide = names.lazy.compactMap({ library.guide(named: $0) }).first {
                NavigationLink {
                    ExerciseGuideDetail(guide: guide, library: library)
                } label: {
                    exerciseGuideText("guide.title").font(.footnote)
                }
                .accessibilityLabel(Text(verbatim: "\(exerciseGuideString("guide.title")): \(guide.title(language: exerciseGuideLanguage(locale)))"))
                .accessibilityIdentifier("exercise-guide-link")
            }
        }
        .task { await store.load() }
    }
}

struct ExerciseGuideDetail: View {
    let guide: ExerciseGuide
    let library: ExerciseGuideLibrary

    @Environment(\.locale) private var locale
    @Environment(ClubAccount.self) private var account
    @AppStorage(presetKey) private var presetName = EquipmentPreset.any.rawValue

    private var kit: Set<String>? { (EquipmentPreset(rawValue: presetName) ?? .any).kit(owner: account.session?.owner) }

    var body: some View {
        let language = exerciseGuideLanguage(locale)
        let how = guide.instructions(language: language)
        let cues = guide.cues(language: language)
        let alternatives = library.alternatives(to: guide, availableEquipment: kit)
        List {
            if let diagram = guide.diagram {
                Section { ExerciseGuideDiagram(kind: diagram).frame(maxWidth: .infinity) }
            }
            if !how.setup.isEmpty {
                Section { Text(verbatim: how.setup) } header: { exerciseGuideText("guide.setup") }
            }
            if !how.steps.isEmpty {
                Section {
                    ForEach(Array(how.steps.enumerated()), id: \.offset) { index, step in
                        Text(verbatim: "\(index + 1). \(step)")
                    }
                } header: { exerciseGuideText("guide.steps") }
            }
            if !cues.isEmpty { list("guide.cues", cues) }
            if !how.mistakes.isEmpty { list("guide.mistakes", how.mistakes) }
            if !how.easier.isEmpty || !how.harder.isEmpty {
                Section {
                    if !how.easier.isEmpty { labelled("guide.easier", how.easier) }
                    if !how.harder.isEmpty { labelled("guide.harder", how.harder) }
                }
            }
            Section {
                labelled("guide.required", guide.required.isEmpty ? exerciseGuideString("guide.noEquipment") : equipmentSummary(guide.required))
                if let kit, !Set(guide.required).isSubset(of: kit) {
                    exerciseGuideText("guide.kitMissing").foregroundStyle(.secondary)
                }
                labelled("guide.primary", muscleSummary(guide.musclesPrimary))
                if !guide.musclesSecondary.isEmpty { labelled("guide.secondary", muscleSummary(guide.musclesSecondary)) }
            }
            if !alternatives.isEmpty {
                Section {
                    ForEach(alternatives) { other in
                        NavigationLink {
                            ExerciseGuideDetail(guide: other, library: library)
                        } label: { Text(verbatim: other.title(language: language)) }
                    }
                } header: { exerciseGuideText("guide.alternatives") }
            }
        }
        .navigationTitle(Text(verbatim: guide.title(language: language)))
        .navigationBarTitleDisplayMode(.inline)
    }

    private func list(_ header: LocalizedStringKey, _ lines: [String]) -> some View {
        Section {
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in Text(verbatim: line) }
        } header: { exerciseGuideText(header) }
    }

    private func labelled(_ label: LocalizedStringKey, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            exerciseGuideText(label).font(.footnote).foregroundStyle(.secondary)
            Text(verbatim: value)
        }
        .accessibilityElement(children: .combine)
    }
}

func exerciseGuideText(_ key: LocalizedStringKey) -> Text {
    Text(key, tableName: "ExerciseGuide")
}

func exerciseGuideString(_ key: String) -> String {
    Bundle.main.localizedString(forKey: key, value: key, table: "ExerciseGuide")
}

private func exerciseGuideLanguage(_ locale: Locale) -> String {
    locale.language.languageCode?.identifier == "bg" ? "bg" : "en"
}

private func equipmentSummary(_ keys: [String]) -> String {
    keys.isEmpty
        ? exerciseGuideString("guide.noEquipment")
        : keys.map { exerciseGuideString("equipment.\($0)") }.formatted(.list(type: .and, width: .narrow))
}

private func muscleSummary(_ keys: [String]) -> String {
    keys.map { exerciseGuideString("muscle.\($0)") }.formatted(.list(type: .and, width: .narrow))
}
