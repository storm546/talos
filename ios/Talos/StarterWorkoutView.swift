import SwiftUI
import TalosCore

private func starterText(_ key: LocalizedStringKey) -> Text { Text(key, tableName: "StarterWorkout") }

/// Guest-only guided workouts. State lives in its own defaults key, apart from any account, and
/// nothing here uses the network or asks for a permission.
struct StarterWorkoutView: View {
    private static let storeKey = "guest.starterWorkout"

    let prefersUntrackedMovement: Bool

    @State private var state = StarterWorkoutView.load()
    @State private var untracked = false

    private static func load() -> StarterWorkoutState {
        UserDefaults.standard.data(forKey: storeKey)
            .flatMap { try? JSONDecoder().decode(StarterWorkoutState.self, from: $0) } ?? StarterWorkoutState()
    }

    private func change(_ edit: (inout StarterWorkoutState) -> Void) {
        edit(&state)
        UserDefaults.standard.set(try? JSONEncoder().encode(state), forKey: Self.storeKey)
    }

    var body: some View {
        List {
            if prefersUntrackedMovement || untracked {
                untrackedSection
            } else if let session = state.session {
                active(session)
            } else {
                options
            }
        }
        .navigationTitle(Text("starter.title", tableName: "StarterWorkout"))
    }

    private var untrackedSection: some View {
        Section {
            starterText("starter.untracked.note")
            if !prefersUntrackedMovement {
                Button { untracked = false } label: { starterText("starter.back") }
                    .accessibilityIdentifier("starter-workout-back")
            }
        }
    }

    @ViewBuilder private var options: some View {
        Section {
            starterText("starter.intro")
            starterText("starter.guest")
        }
        if let last = state.lastSession {
            Section {
                (last == .ownPlan ? starterText("starter.session.ownPlan") : last == .short ? starterText("starter.session.short")
                    : starterText("starter.session.long"))
                starterText("starter.result \(state.lastDone)")
            } header: { starterText("starter.last") }
        }
        if state.completions > 0 { starterText("starter.completions \(state.completions)") }
        Section {
            ForEach(StarterWorkoutState.Session.allCases) { session in
                Button { change { $0.start(session) } } label: {
                    switch session {
                    case .short: starterText("starter.start.short")
                    case .long: starterText("starter.start.long")
                    case .ownPlan: starterText("starter.start.ownPlan")
                    }
                }
                .accessibilityIdentifier("starter-workout-\(session.rawValue)")
            }
            Button {
                change { $0.resetActive() }
                untracked = true
            } label: { starterText("starter.untracked") }
                .accessibilityIdentifier("starter-workout-untracked")
        }
    }

    @ViewBuilder private func active(_ session: StarterWorkoutState.Session) -> some View {
        Section {
            if session == .ownPlan {
                starterText("starter.ownPlan.how")
                starterText("starter.elapsed")
                if let started = state.startedAt { Text(started, style: .timer).font(.title.monospacedDigit()) }
            } else {
                starterText("starter.step \(state.step + 1) \(state.total)")
                if let movement = state.movement { movementText(movement, minutes: session == .short ? 1 : 2) }
                if let started = state.startedAt { Text(started, style: .timer).font(.footnote.monospacedDigit()) }
            }
        }
        Section {
            let last = session == .ownPlan || state.step + 1 >= state.total
            Button { change { $0.advance(done: true) } } label: {
                session == .ownPlan ? starterText("starter.ownPlan.done") : last ? starterText("starter.doneFinish") : starterText("starter.doneNext")
            }
            .accessibilityIdentifier("starter-workout-done")
            if session != .ownPlan {
                Button { change { $0.advance(done: false) } } label: { starterText("starter.skip") }
                    .accessibilityIdentifier("starter-workout-skip")
            }
            if session == .ownPlan || !last {
                Button { change { $0.advance(done: false, finish: true) } } label: {
                    session == .ownPlan ? starterText("starter.ownPlan.end") : starterText("starter.end")
                }
                .accessibilityIdentifier("starter-workout-end")
            }
        }
    }

    @ViewBuilder private func movementText(_ movement: StarterWorkoutState.Movement, minutes: Int) -> some View {
        switch movement {
        case .march:
            starterText("starter.march").font(.headline)
            starterText("starter.march.how \(minutes)")
            starterText("starter.march.easy")
        case .chair:
            starterText("starter.chair").font(.headline)
            starterText("starter.chair.how")
            starterText("starter.chair.easy")
        case .wall:
            starterText("starter.wall").font(.headline)
            starterText("starter.wall.how")
            starterText("starter.wall.easy")
        case .heels:
            starterText("starter.heels").font(.headline)
            starterText("starter.heels.how")
            starterText("starter.heels.easy")
        case .ease:
            starterText("starter.ease").font(.headline)
            starterText("starter.ease.how \(minutes)")
            starterText("starter.ease.easy")
        case .ownPlan:
            starterText("starter.ownPlan.how")
        }
    }
}
