import SwiftUI
import TalosCore

struct TodayLayoutSettingsView: View {
    private struct RatingSource: Equatable {
        let sessionID: UUID
        let revision: Int
        let enabled: Bool
    }

    @Binding var layout: TodayLayout
    let session: ClubSession
    let sessionID: UUID
    let date: Date
    @Environment(ClubAccount.self) private var account
    @Environment(\.locale) private var locale
    @AppStorage private var learningEnabled: Bool
    @State private var savedRatings: (source: RatingSource, days: Set<String>)?
    @Environment(\.dismiss) private var dismiss
    @State private var editMode: EditMode = .inactive

    init(layout: Binding<TodayLayout>, session: ClubSession, sessionID: UUID, date: Date) {
        _layout = layout
        self.session = session
        self.sessionID = sessionID
        self.date = date
        _learningEnabled = AppStorage(wrappedValue: false, AdaptiveLearning.preferenceKey(owner: session.owner))
    }

    var body: some View {
        let journal = WorkoutReflectionStore.journal
        let source = RatingSource(sessionID: sessionID, revision: journal.revision(for: session),
                                  enabled: learningEnabled && account.sessionID == sessionID && account.session?.owner == session.owner)
        NavigationStack {
            List {
                Section {
                    todayLayoutText(editMode.isEditing ? "layout.reorderHint" : "layout.hint")
                        .foregroundStyle(.secondary)
                }
                if source.enabled, !editMode.isEditing, let savedRatings, savedRatings.source == source {
                    let dates = layout.weekPlacementEvidence(ratedDays: savedRatings.days, through: date)
                    if !dates.isEmpty, let index = layout.visible.firstIndex(of: .week) {
                        Section {
                            let labels = dates.map { $0.formatted(.dateTime.month(.abbreviated).day().locale(locale)) }
                                .formatted(.list(type: .and).locale(locale))
                            todayLayoutText("layout.ratingsReason \(dates.count) \(labels)")
                                .foregroundStyle(.secondary)
                                .privacySensitive()
                            Button {
                                layout.move(IndexSet(integer: index), to: 0)
                            } label: { todayLayoutText("layout.moveWeekFirst") }
                            .accessibilityIdentifier("today-layout-move-week-first")
                        }
                    }
                }
                Section {
                    ForEach(editMode.isEditing ? layout.visible : layout.ordered) { card in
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
            .task(id: source) {
                guard source.enabled, let entries = try? journal.entries(for: session) else {
                    savedRatings = nil
                    return
                }
                savedRatings = (source, Set(entries.map(\.workout.day)))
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
