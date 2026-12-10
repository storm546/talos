import SwiftUI
import TalosCore

private func starterText(_ key: LocalizedStringKey) -> Text { Text(key, tableName: "StarterWorkout") }

/// Guided workouts stored on this device for the session's owner or the shared guest profile.
@MainActor
struct StarterWorkoutView: View {
    private static let storeKey = "guest.starterWorkout"

    let owner: String?
    let sessionID: UUID
    let preferences: StarterPreferences

    @Environment(ClubAccount.self) private var account
    @State private var state: StarterWorkoutState?
    @State private var untracked = false
    @State private var storageError = false

    private var ownsSession: Bool {
        sessionID == account.sessionID && owner == account.session?.owner
    }

    private var hasGuidance: Bool {
        preferences.topics.contains { StarterGuidanceView.hasGuidance($0, movement: true) }
    }

    private var sessions: [StarterWorkoutState.Session] {
        if preferences.movementPlan { return [.ownPlan] }
        return owner == nil || hasGuidance ? StarterWorkoutState.Session.allCases : [.short, .long]
    }

    private func read(_ file: URL) throws -> StarterWorkoutState {
        do {
            return try JSONDecoder().decode(StarterWorkoutState.self, from: Data(contentsOf: file))
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile {
            return StarterWorkoutState()
        }
    }

    private func reload() {
        state = nil
        storageError = false
        guard ownsSession, !preferences.untrackedMovement, !untracked else { return }
        if let owner {
            do {
                state = try read(StrengthWorkoutStore.protectedFile(in: "StarterWorkouts", owner: owner))
            } catch {
                storageError = true
            }
        } else {
            state = UserDefaults.standard.data(forKey: Self.storeKey)
                .flatMap { try? JSONDecoder().decode(StarterWorkoutState.self, from: $0) } ?? StarterWorkoutState()
        }
    }

    private func change(_ edit: (inout StarterWorkoutState) -> Void) {
        guard ownsSession, !preferences.untrackedMovement, !untracked, var next = state else { return }
        do {
            if let owner {
                let file = try StrengthWorkoutStore.protectedFile(in: "StarterWorkouts", owner: owner)
                let saved = try read(file)
                guard saved == next else {
                    state = saved
                    storageError = false
                    return
                }
                edit(&next)
                try JSONEncoder().encode(next).write(to: file, options: [.atomic, .completeFileProtection])
            } else {
                edit(&next)
                UserDefaults.standard.set(try JSONEncoder().encode(next), forKey: Self.storeKey)
            }
            state = next
            storageError = false
        } catch {
            storageError = true
        }
    }

    var body: some View {
        List {
            if ownsSession {
                if preferences.untrackedMovement || untracked {
                    untrackedSection
                } else if let state {
                    if let session = state.session, sessions.contains(session), state.movement != nil {
                        active(session, state: state)
                    } else {
                        options(state)
                    }
                }
                if !preferences.untrackedMovement, !untracked, storageError {
                    Section {
                        starterText("starter.storage.error")
                        if state == nil { Button("common.retry", action: reload) }
                    }
                }
            }
        }
        .navigationTitle(Text("starter.title", tableName: "StarterWorkout"))
        .onAppear(perform: reload)
        .onChange(of: preferences.untrackedMovement) { reload() }
    }

    @ViewBuilder private var untrackedSection: some View {
        Section {
            starterText("starter.untracked.note")
            if !preferences.untrackedMovement {
                Button {
                    untracked = false
                    reload()
                } label: { starterText("starter.back") }
                    .accessibilityIdentifier("starter-workout-back")
            }
        }
        if hasGuidance {
            Section { StarterGuidanceView(topics: preferences.topics, movement: true) }
        }
    }

    @ViewBuilder private func options(_ state: StarterWorkoutState) -> some View {
        Section {
            starterText(preferences.movementPlan ? "starter.ownPlan.how" : "starter.intro")
            starterText(owner == nil ? "starter.guest" : "starter.local")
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
            ForEach(sessions) { session in
                Button { change { $0.start(session) } } label: {
                    switch session {
                    case .short: starterText("starter.start.short")
                    case .long: starterText("starter.start.long")
                    case .ownPlan: starterText("starter.start.ownPlan")
                    }
                }
                .accessibilityIdentifier("starter-workout-\(session.rawValue)")
            }
            Button { untracked = true } label: { starterText("starter.untracked") }
                .accessibilityIdentifier("starter-workout-untracked")
        }
    }

    @ViewBuilder private func active(_ session: StarterWorkoutState.Session, state: StarterWorkoutState) -> some View {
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
