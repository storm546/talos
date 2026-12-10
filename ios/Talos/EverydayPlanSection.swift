import SwiftUI
import TalosCore
import UIKit

@MainActor
struct EverydayPlanSection: View {
    let owner: String?
    @Environment(ClubAccount.self) private var account
    @Environment(\.scenePhase) private var scenePhase
    @State private var date = Date()
    @State private var choice: EverydayPlan.Choice?
    @State private var completedDays = 0
    @State private var choosing = false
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
                Text("everyday.prompt")
                Button("everyday.choose") { choosing = true }.accessibilityIdentifier("everyday-choose")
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
    }
}
