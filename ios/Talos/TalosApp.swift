import SwiftUI
import TalosCore

@main
struct TalosApp: App {
    @UIApplicationDelegateAdaptor(CheckInReminderDelegate.self) private var reminderDelegate
    @State private var account = ClubAccount()
    @AppStorage("app.language") private var language = "system"
    @AppStorage("app.appearance") private var appearance = "system"

    var body: some Scene {
        WindowGroup {
            TalosTabs()
                .task { await RunningIntervals.shared.removeOrphanedAlerts() }
                .id(account.sessionID)
                .modifier(CheckInReminderLifecycle())
                .syncPendingFoodLogs(account: account)
                .environment(account)
                .environment(\.locale, language == "system" ? .autoupdatingCurrent : Locale(identifier: language))
                .preferredColorScheme(appearance == "dark" ? .dark : appearance == "light" ? .light : nil)
        }
    }
}

private struct TalosTabs: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        TabView {
            NavigationStack { TodayView() }
                .tabItem { Label("tab.today", systemImage: "gauge.with.dots.needle.67percent") }
            NavigationStack { TechniqueView() }
                .tabItem { Label("tab.technique", systemImage: "viewfinder") }
            NavigationStack { FoodView() }
                .tabItem { Label("tab.food", systemImage: "fork.knife") }
            NavigationStack { TrainingView() }
                .tabItem { Label("tab.training", systemImage: "dumbbell") }
            NavigationStack { ProfileView() }
                .tabItem { Label("tab.profile", systemImage: "person.crop.circle") }
        }
        .tint(scheme == .dark ? Color(red: 1, green: 0.83, blue: 0) : Color(red: 0.48, green: 0.35, blue: 0))
    }
}

private struct TechniqueView: View {
    @Environment(ClubAccount.self) private var account

    var body: some View {
        Group {
            if account.session?.user.role == "athlete" {
                TechniqueHistoryView()
            } else {
                List {
                    importJump
                    importForm
                    Text("technique.guest").foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle("tab.technique")
        .toolbar {
            if account.session?.user.role == "athlete" {
                ToolbarItemGroup(placement: .topBarLeading) {
                    importJump.labelStyle(.iconOnly)
                    importForm.labelStyle(.iconOnly)
                }
            }
        }
    }

    private var importForm: some View {
        NavigationLink {
            RecordedFormCatalogueView()
        } label: {
            Label {
                Text("recordedForm.title", tableName: "RecordedForm")
            } icon: { Image(systemName: "figure.strengthtraining.traditional") }
        }
        .accessibilityIdentifier("recorded-form-link")
    }

    private var importJump: some View {
        NavigationLink {
            RecordedJumpView()
        } label: {
            Label("technique.importJump", systemImage: "video")
        }
    }
}

private struct FoodView: View {
    @Environment(ClubAccount.self) private var account

    var body: some View {
        Group {
            if account.session?.user.role == "athlete" {
                NutritionTodayView()
            } else {
                List {
                    shoppingList
                    Text("food.guest").foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle("tab.food")
        .toolbar {
            if account.session?.user.role == "athlete" {
                ToolbarItem(placement: .topBarLeading) { shoppingList }
            }
        }
    }

    private var shoppingList: some View {
        NavigationLink {
            ShoppingListView()
        } label: {
            Label { Text("shopping.title", tableName: "Shopping") } icon: { Image(systemName: "cart") }
        }
    }
}

private struct TrainingView: View {
    @Environment(ClubAccount.self) private var account

    var body: some View {
        List {
            NavigationLink {
                ToolkitView()
            } label: {
                Label("training.toolkit", systemImage: "function")
            }
            NavigationLink {
                IntervalTimerView()
            } label: {
                Label("training.timers", systemImage: "timer")
            }
            NavigationLink {
                YogaPracticeView()
            } label: {
                Label {
                    Text("yoga.title", tableName: "Yoga")
                } icon: { Image(systemName: "figure.mind.and.body") }
            }
            .accessibilityIdentifier("yoga-training-link")
            if account.session?.user.role == "athlete" {
                NavigationLink {
                    TrainingWorkoutsView()
                } label: {
                    Label("training.workouts", systemImage: "list.bullet.clipboard")
                }
            }
        }
        .navigationTitle("tab.training")
    }
}

private struct ProfileView: View {
    @Environment(ClubAccount.self) private var account
    @AppStorage("app.language") private var language = "system"
    @AppStorage("app.appearance") private var appearance = "system"
    @State private var signingIn = false
    @State private var signOutError = false

    var body: some View {
        List {
            Section("profile.account") {
                if let session = account.session {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(session.user.name).font(.headline)
                        Text(session.server.host() ?? session.server.absoluteString)
                            .foregroundStyle(.secondary)
                    }
                    if session.user.role == "athlete" {
                        NavigationLink {
                            HealthReviewView()
                                .id(account.sessionID)
                        } label: {
                            Label("profile.health", systemImage: "heart.text.square")
                        }
                        NavigationLink {
                            CheckInReminderView()
                        } label: {
                            Label {
                                Text("reminders.title", tableName: "Reminders")
                            } icon: { Image(systemName: "bell") }
                        }
                    }
                    Button("profile.signOut", role: .destructive) {
                        do { try account.signOut() } catch { signOutError = true }
                    }
                } else {
                    Button("profile.signIn") { signingIn = true }
                }
            }

            Section("profile.preferences") {
                Picker("profile.language", selection: $language) {
                    Text("profile.system").tag("system")
                    Text(verbatim: "English").tag("en")
                    Text(verbatim: "Български").tag("bg")
                }
                Picker("profile.appearance", selection: $appearance) {
                    Text("profile.system").tag("system")
                    Text("profile.dark").tag("dark")
                    Text("profile.light").tag("light")
                }
            }
        }
        .navigationTitle("tab.profile")
        .sheet(isPresented: $signingIn) { NavigationStack { SignInView() } }
        .alert("profile.signOutError", isPresented: $signOutError) { Button("common.ok", role: .cancel) {} }
    }
}
