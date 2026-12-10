import SwiftUI
import TalosCore
import UIKit

private func starterFoodText(_ key: LocalizedStringKey) -> Text { Text(key, tableName: "StarterFood") }

@MainActor
struct StarterFoodView: View {
    private struct Snapshot {
        let sessionID: UUID
        let record: StarterPreferencesStore.Record
    }

    @Environment(ClubAccount.self) private var account
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var snapshot: Snapshot?
    @State private var day = talosDay()
    @State private var storageError = false
    /// Set only from a verified club response for the current athlete; true overrides the stored age.
    @State private var clubMinor = false

    private let owner: String?

    init(owner: String?) {
        self.owner = owner
    }

    var body: some View {
        List {
            if let snapshot, owns(snapshot.sessionID) {
                let preferences = snapshot.record.preferences
                let untracked = preferences.topics.contains(.eatingDisorder)
                Section {
                    if untracked {
                        starterFoodText("starter.food.untracked")
                            .accessibilityIdentifier("starter-food-untracked")
                    } else if preferences.foodPlan {
                        starterFoodText("starter.food.existing")
                            .accessibilityIdentifier("starter-food-plan")
                    } else {
                        starterFoodText("starter.food.familiar")
                            .accessibilityIdentifier("starter-food-general")
                    }
                    if clubMinor || preferences.age == .minor {
                        starterFoodText("starter.food.young")
                            .accessibilityIdentifier("starter-food-minor")
                    }
                }
                NavigationLink {
                    if owns(snapshot.sessionID) { ShoppingListView() }
                } label: {
                    Label { Text("shopping.title", tableName: "Shopping") } icon: { Image(systemName: "cart") }
                }
                .accessibilityIdentifier("starter-shopping-open")
                if untracked {
                    Button { dismiss() } label: { starterFoodText("starter.food.return") }
                        .buttonStyle(SignalButtonStyle())
                        .accessibilityIdentifier("starter-food-return")
                }
                if preferences.topics.contains(where: { StarterGuidanceView.hasGuidance($0, movement: false) }) {
                    Section { StarterGuidanceView(topics: preferences.topics, movement: false) }
                }
                if !untracked {
                    let shownDay = day
                    let chosen = snapshot.record.mealChosenDay == shownDay
                    Section {
                        if chosen {
                            starterFoodText("starter.food.chosen")
                            Button { changeChoice(false, day: shownDay, sessionID: snapshot.sessionID) } label: {
                                starterFoodText("starter.food.undo")
                            }
                            .accessibilityIdentifier("starter-food-undo")
                        } else {
                            Button { changeChoice(true, day: shownDay, sessionID: snapshot.sessionID) } label: {
                                starterFoodText("starter.food.pick")
                            }
                            .buttonStyle(SignalButtonStyle())
                            .accessibilityIdentifier("starter-food-pick")
                        }
                        if storageError { starterFoodText("starter.food.storageError") }
                    }
                }
            } else if storageError && owner == account.session?.owner {
                Section {
                    starterFoodText("starter.food.storageError")
                    Button("common.retry", action: reload)
                }
            }
        }
        .navigationTitle(starterFoodText("starter.food.title"))
        .onAppear(perform: reload)
        .task(id: account.sessionID) { await loadClubAge() }
        .onChange(of: account.sessionID) { reload() }
        .onChange(of: scenePhase) { if scenePhase == .active { reload() } }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
            day = talosDay()
        }
    }

    private func owns(_ sessionID: UUID) -> Bool {
        sessionID == account.sessionID && owner == account.session?.owner
    }

    private func loadClubAge() async {
        guard let session = account.session else {
            clubMinor = false
            return
        }
        // Stale view for another owner: no request and no state change.
        guard owner == session.owner else { return }
        clubMinor = false
        let sessionID = account.sessionID
        let verified = await ClubAPI(server: session.server).verifiedClubMinor(session: session) == true
        // Apply only if the same athlete and owner are still current and the task was not cancelled.
        guard !Task.isCancelled, owns(sessionID), account.session?.owner == session.owner else { return }
        clubMinor = verified
    }

    private func reload() {
        let sessionID = account.sessionID
        snapshot = nil
        storageError = false
        day = talosDay()
        guard owns(sessionID) else { return }
        do {
            snapshot = Snapshot(sessionID: sessionID, record: try StarterPreferencesStore.foodRecord(owner: owner))
        } catch {
            storageError = true
        }
    }

    private func changeChoice(_ chosen: Bool, day: String, sessionID: UUID) {
        guard owns(sessionID) else { return }
        guard day == talosDay() else {
            reload()
            return
        }
        if StarterPreferencesStore.setMealChosen(chosen, day: day, owner: owner) {
            dismiss()
        } else {
            reload()
            storageError = true
        }
    }
}
