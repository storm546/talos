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
                        if editMode.isEditing {
                            todayCardText(card)
                        } else {
                            let hidden = layout.hidden.contains(card)
                            Button {
                                layout.setHidden(!hidden, card: card)
                            } label: {
                                HStack {
                                    todayCardText(card)
                                    Spacer()
                                    Image(systemName: hidden ? "eye.slash" : "eye")
                                        .foregroundStyle(.secondary)
                                        .accessibilityHidden(true)
                                }
                                .contentShape(Rectangle())
                            }
                            .accessibilityValue(todayLayoutText(hidden ? "layout.hidden" : "layout.visible"))
                            .accessibilityIdentifier("today-layout-visibility-\(card.id)")
                            .moveDisabled(true)
                        }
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
