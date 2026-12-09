import SwiftUI

public enum TodayCard: String, CaseIterable, Identifiable, Codable, Sendable {
    case readiness, plan, checkIn = "checkin", sleep, nutrition, training, weight, steps
    case body, form, week, records, nextSession = "next_session", messages

    public var id: String { rawValue }
}

public struct TodayLayout: Codable, Equatable, Sendable {
    public private(set) var ordered: [TodayCard]
    public private(set) var hidden: Set<TodayCard>

    public init() {
        ordered = TodayCard.allCases
        hidden = []
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let stored = try container.decodeIfPresent([TodayCard].self, forKey: .ordered) ?? []
        var seen = Set<TodayCard>()
        // Drop duplicates and append cards missing from older saved layouts.
        ordered = (stored + TodayCard.allCases).filter { seen.insert($0).inserted }
        hidden = try container.decodeIfPresent(Set<TodayCard>.self, forKey: .hidden) ?? []
    }

    public var visible: [TodayCard] { ordered.filter { !hidden.contains($0) } }

    public mutating func setHidden(_ hidden: Bool, card: TodayCard) {
        if hidden { self.hidden.insert(card) } else { self.hidden.remove(card) }
    }

    public mutating func move(_ source: IndexSet, to destination: Int) {
        ordered.move(fromOffsets: source, toOffset: destination)
    }
}

struct TodayLayoutSettingsView: View {
    @Binding var layout: TodayLayout
    @Environment(\.dismiss) private var dismiss

    init(layout: Binding<TodayLayout>) { _layout = layout }

    var body: some View {
        NavigationStack {
            List {
                Section { todayLayoutText("layout.hint").foregroundStyle(.secondary) }
                Section {
                    ForEach(layout.ordered) { card in
                        Toggle(isOn: Binding(
                            get: { !layout.hidden.contains(card) },
                            set: { layout.setHidden(!$0, card: card) }
                        )) { todayCardText(card) }
                    }
                    .onMove { layout.move($0, to: $1) }
                }
                Section {
                    Button(role: .destructive) { layout = TodayLayout() } label: { todayLayoutText("layout.reset") }
                        .disabled(layout == TodayLayout())
                }
            }
            .environment(\.editMode, .constant(.active))
            .navigationTitle(todayLayoutText("layout.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button { dismiss() } label: { todayLayoutText("layout.close") }
                }
            }
        }
    }
}

func todayLayoutText(_ key: LocalizedStringKey) -> Text {
    Text(key, tableName: "TodayLayout")
}

func todayCardText(_ card: TodayCard) -> Text {
    switch card {
    case .readiness: todayLayoutText("layout.card.readiness")
    case .plan: todayLayoutText("layout.card.plan")
    case .checkIn: todayLayoutText("layout.card.checkIn")
    case .sleep: todayLayoutText("layout.card.sleep")
    case .nutrition: todayLayoutText("layout.card.nutrition")
    case .training: todayLayoutText("layout.card.training")
    case .weight: todayLayoutText("layout.card.weight")
    case .steps: todayLayoutText("layout.card.steps")
    case .body: todayLayoutText("layout.card.body")
    case .form: todayLayoutText("layout.card.form")
    case .week: todayLayoutText("layout.card.week")
    case .records: todayLayoutText("layout.card.records")
    case .nextSession: todayLayoutText("layout.card.nextSession")
    case .messages: todayLayoutText("layout.card.messages")
    }
}
