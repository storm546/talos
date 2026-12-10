import SwiftUI
import TalosCore
import UIKit

@MainActor
struct EverydayPlanSection: View {
    let owner: String?
    let wellbeingRevision: Int
    @Environment(ClubAccount.self) private var account
    @Environment(\.scenePhase) private var scenePhase
    @State private var date = Date()
    @State private var choice: EverydayPlan.Choice?
    @State private var completedDays = 0
    @State private var choosing = false
    @State private var suggestion: EverydayPlan.Suggestion?
    @State private var hasDismissals = false
    @State private var paused = false
    private var day: String { talosDay(date) }

    var body: some View {
        Section {
            if let choice {
                actionLabel(choice.action).accessibilityIdentifier("everyday-selected")
                if !choice.done {
                    switch choice.action {
                    case .walk:
                        NavigationLink { OutdoorCardioView() } label: { Text("everyday.openWalk") }
                    case .stretch:
                        NavigationLink { YogaPracticeView() } label: { Text("everyday.openStretch") }
                    case .meal:
                        NavigationLink { StarterFoodView(owner: owner) } label: { Text("everyday.openMeal") }
                    case .rest:
                        EmptyView()
                    }
                }
                if choice.done { Text("everyday.done") }
                Button(choice.done ? "everyday.undo" : "everyday.mark") {
                    save(.init(choice.action, done: !choice.done))
                }.accessibilityIdentifier("everyday-toggle")
                Button("everyday.change") { choosing = true }.accessibilityIdentifier("everyday-choose")
            } else {
                if let suggestion {
                    switch suggestion {
                    case let .lowEnergy(value):
                        Text("everyday.lowEnergy \(value)")
                    case let .repeated(_, days):
                        Text("everyday.repeated \(days)")
                    }
                    Button {
                        guard suggestion == currentSuggestion(at: .now) else { refresh(); return }
                        save(.init(suggestion.action))
                    } label: { actionLabel(suggestion.action) }
                    .accessibilityIdentifier("everyday-suggestion")
                    Button("everyday.notToday") {
                        let now = Date()
                        guard suggestion == currentSuggestion(at: now) else { refresh(); return }
                        EverydayPlan.updateDismissals(suggestion.action, owner: owner, day: day, now: now)
                        refresh()
                    }.accessibilityIdentifier("everyday-suggestion-dismiss")
                } else {
                    Text("everyday.prompt")
                }
                Button("everyday.choose") { choosing = true }.accessibilityIdentifier("everyday-choose")
                if paused || suggestion != nil || hasDismissals {
                    Button(paused ? "everyday.resume" : "everyday.pause") {
                        guard owner == account.session?.owner else { return }
                        UserDefaults.standard.set(!paused, forKey: EverydayPlan.pauseKey(owner: owner))
                        refresh()
                    }.accessibilityIdentifier("everyday-suggestions-pause")
                }
            }
            if hasDismissals {
                Button("everyday.restoreSuggestions") {
                    guard owner == account.session?.owner else { return }
                    EverydayPlan.updateDismissals(nil, owner: owner, day: day)
                    refresh()
                }.accessibilityIdentifier("everyday-suggestion-restore")
            }
            if completedDays > 0 {
                Text("everyday.week \(completedDays)").foregroundStyle(.secondary)
                    .accessibilityIdentifier("everyday-week")
            }
        } header: { Text("everyday.title") }
        .confirmationDialog("everyday.choose", isPresented: $choosing, titleVisibility: .visible) {
            ForEach(EverydayPlan.Action.allCases, id: \.self) { action in
                Button { save(choice?.action == action ? choice : .init(action)) } label: { actionLabel(action) }
                    .accessibilityIdentifier("everyday-action-" + action.rawValue)
            }
            if choice != nil { Button("everyday.clear", role: .destructive) { save(nil) } }
            Button("common.cancel", role: .cancel) {}
        }
        .onAppear(perform: refresh)
        .onReceive(NotificationCenter.default.publisher(for: EverydayPlan.didChange).receive(on: RunLoop.main)) { _ in
            refresh()
        }
        .onChange(of: wellbeingRevision) { _, _ in refresh() }
        .onChange(of: account.sessionID) { _, _ in choosing = false; refresh() }
        .onChange(of: scenePhase) { _, phase in if phase == .active { refresh() } }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
            choosing = false
            refresh()
        }
    }

    private func actionLabel(_ action: EverydayPlan.Action) -> Text {
        switch action {
        case .walk: Text("everyday.walk")
        case .stretch: Text("everyday.stretch")
        case .meal: Text("everyday.meal")
        case .rest: Text("everyday.rest")
        }
    }

    private func save(_ next: EverydayPlan.Choice?) {
        guard owner == account.session?.owner else { return }
        EverydayPlan.save(next, owner: owner, day: day)
        refresh()
    }

    private func refresh() {
        date = Date()
        choice = EverydayPlan.choice(owner: owner, day: day)
        completedDays = EverydayPlan.completedDays(owner: owner, now: date)
        paused = UserDefaults.standard.bool(forKey: EverydayPlan.pauseKey(owner: owner))
        hasDismissals = EverydayPlan.hasDismissalsToday(owner: owner, now: date)
        suggestion = currentSuggestion(at: date)
    }

    private func currentSuggestion(at now: Date) -> EverydayPlan.Suggestion? {
        guard owner == account.session?.owner, !paused, choice == nil,
              let journal = try? PersonalWellbeingSection.read(owner: owner) else { return nil }
        return EverydayPlan.suggestion(owner: owner, energy: journal.entry(talosDay(now))?.energy, now: now)
    }
}
