import SwiftUI
import TalosCore

struct TodayLayoutSettingsView: View {
    @Binding var layout: TodayLayout
    @Environment(\.dismiss) private var dismiss
    @State private var editMode: EditMode = .inactive

    init(layout: Binding<TodayLayout>) { _layout = layout }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    todayLayoutText(editMode.isEditing ? "layout.reorderHint" : "layout.hint")
                        .foregroundStyle(.secondary)
                }
                Section {
                    ForEach(layout.ordered) { card in
                        HStack {
                            todayCardText(card)
                                .accessibilityHidden(!editMode.isEditing)
                            if !editMode.isEditing {
                                Spacer()
                                Toggle(isOn: Binding(
                                    get: { !layout.hidden.contains(card) },
                                    set: { layout.setHidden(!$0, card: card) }
                                )) { todayCardText(card) }
                                    .toggleStyle(.switch)
                                    .labelsHidden()
                                    .fixedSize()
                                    .accessibilityIdentifier("today-layout-toggle-\(card.id)")
                            }
                        }
                        .moveDisabled(!editMode.isEditing)
                    }
                    .onMove { layout.move($0, to: $1) }
                }
                Section {
                    Button(role: .destructive) { layout = TodayLayout() } label: { todayLayoutText("layout.reset") }
                        .disabled(layout == TodayLayout())
                }
            }
            .environment(\.editMode, $editMode)
            .navigationTitle(todayLayoutText("layout.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        withAnimation { editMode = editMode.isEditing ? .inactive : .active }
                    } label: {
                        todayLayoutText(editMode.isEditing ? "layout.reorderDone" : "layout.reorder")
                    }
                }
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
