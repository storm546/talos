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
                .modifier(CheckInReminderLifecycle())
                .syncPendingFoodLogs(account: account)
                .environment(account)
                .environment(\.locale, language == "system" ? .autoupdatingCurrent : Locale(identifier: language))
                .preferredColorScheme(appearance == "dark" ? .dark : appearance == "light" ? .light : nil)
        }
    }
}

@MainActor
private struct TalosTabs: View {
    private struct PendingSignIn: Identifiable {
        let id = UUID()
        var tool: TalosTool?
    }

    private struct StackIdentity: Hashable {
        let tab: TalosTab
        let session: UUID
        let revision: UUID?
    }

    private struct Destination: Hashable {
        let tool: TalosTool
        let day: String
    }

    @Environment(ClubAccount.self) private var account
    @Environment(\.colorScheme) private var scheme
    @State private var selection = TalosTab.today
    @State private var paths: [TalosTab: NavigationPath] = [:]
    @State private var revisions: [TalosTab: UUID] = [:]
    @State private var navigationSession: UUID?
    @State private var signIn: PendingSignIn?
    @State private var afterSignIn: (tool: TalosTool, session: UUID)?
    @State private var athleteRequired = false
    @State private var shortcuts = TalosToolShortcuts.shared

    var body: some View {
        TabView(selection: $selection) {
            tab(.today, "tab.today", "gauge.with.dots.needle.67percent") { TodayView(requestSignIn: presentSignIn) }
            tab(.technique, "tab.technique", "viewfinder") { TechniqueView(requestSignIn: presentSignIn) }
            tab(.food, "tab.food", "fork.knife") { FoodView() }
            tab(.training, "tab.training", "dumbbell") { TrainingView() }
            tab(.profile, "tab.profile", "person.crop.circle") { ProfileView(requestSignIn: presentSignIn) }
        }
        .tint(scheme == .dark ? Color(red: 1, green: 0.83, blue: 0) : Color(red: 0.48, green: 0.35, blue: 0))
        .onChange(of: account.sessionID, initial: true) { _, _ in
            OutdoorCardioRecorder.shared.selectSession(account)
            resetForSession()
        }
        .onOpenURL { url in
            if let link = WidgetCheckInLink(url: url) {
                let owner = TodaySnapshot.Scope(session: account.session, day: link.day, language: "en")?.owner
                open(link.isAuthorized(by: TodayWidgetBridge.grant(), owner: owner, today: talosDay()) ? .checkin : .today)
            } else if let tool = TalosTool.link(url) { open(tool) }
        }
        .onChange(of: shortcuts.selection, initial: true) { _, _ in
            if let tool = shortcuts.take() { open(tool) }
        }
        .sheet(item: $signIn, onDismiss: resumeAfterSignIn) { pending in
            NavigationStack {
                SignInView(isCurrent: { signIn?.id == pending.id }) {
                    guard let request = signIn, request.id == pending.id, let tool = request.tool else { return }
                    afterSignIn = (tool, account.sessionID)
                }
            }
        }
        .alert(Text("toolRouting.athleteRequired", tableName: "ToolRouting"), isPresented: $athleteRequired) {
            Button("common.ok", role: .cancel) {}
        }
    }

    private func tab<Root: View>(_ tab: TalosTab, _ title: LocalizedStringKey, _ symbol: String,
                                 @ViewBuilder root: () -> Root) -> some View {
        let identity = StackIdentity(tab: tab, session: account.sessionID, revision: revisions[tab])
        let path = Binding(
            get: {
                guard identity.session == account.sessionID, navigationSession == identity.session,
                      identity.revision == revisions[tab] else { return NavigationPath() }
                return paths[tab] ?? NavigationPath()
            },
            set: { value in
                guard identity.session == account.sessionID, navigationSession == identity.session,
                      identity.revision == revisions[tab] else { return }
                paths[tab] = value
            }
        )
        // The tab host owns its stable identity. Only its account-scoped navigation stack is recreated.
        return ZStack {
            NavigationStack(path: path) {
                root().navigationDestination(for: Destination.self, destination: destination)
            }
            .id(identity)
        }
        .tabItem { Label(title, systemImage: symbol) }
        .tag(tab)
    }

    @ViewBuilder
    private func destination(_ route: Destination) -> some View {
        let tool = route.tool
        if tool.access(role: account.session?.user.role) == .open {
            switch tool {
            case .jump: RecordedJumpView()
            case .form: RecordedFormCatalogueView()
            case .cardio: OutdoorCardioView()
            case .rom: FieldTestView(balance: false)
            case .balance: FieldTestView(balance: true)
            case .speed: SpeedTestView()
            case .formHistory: TechniqueHistoryView(kind: .form, requestSignIn: presentSignIn)
            case .jumpHistory: TechniqueHistoryView(kind: .jumps, requestSignIn: presentSignIn)
            case .readiness: ReadinessJumpView()
            case .timer: IntervalTimerView()
            case .calculators: ToolkitView()
            case .yoga: YogaPracticeView()
            case .checkin: CheckInView(day: route.day) {}
            case .workout: StrengthWorkoutView()
            case .plans: WeekOverviewView()
            case .assistant: ClubAssistantView()
            case .diagnostics: PhoneDiagnosticsView()
            case .records: AthleteRecordsView()
            case .load: TrainingLoadView()
            case .scanFood: FoodBarcodeView(day: route.day)
            case .photo: MealReviewView(day: route.day)
            case .mealText: MealReviewView(day: route.day, input: .text)
            case .recipes: NutritionRecipesView(day: route.day)
            case .cook: CookingView(day: route.day)
            case .feedback: AthleteFeedbackView()
            case .leaderboard: ClubLeaderboardView()
            case .sessions: ClubTestSessionsView()
            case .body: BodyMeasurementView()
            case .weight: AthleteWeightView()
            case .today, .nutrition: EmptyView()
            }
        }
    }

    private func presentSignIn() {
        guard account.session == nil, signIn == nil else { return }
        afterSignIn = nil
        signIn = PendingSignIn(tool: nil)
    }

    private func resumeAfterSignIn() {
        guard let pending = afterSignIn else { return }
        afterSignIn = nil
        guard account.sessionID == pending.session else { return }
        open(pending.tool)
    }

    private func open(_ tool: TalosTool) {
        resetForSession()
        athleteRequired = false
        switch tool.access(role: account.session?.user.role) {
        case .signIn:
            if signIn == nil { presentSignIn() }
            signIn?.tool = tool
        case .athleteRequired:
            signIn = nil
            afterSignIn = nil
            athleteRequired = true
            show(.today)
        case .open:
            if signIn != nil {
                afterSignIn = (tool, account.sessionID)
                signIn = nil
            } else {
                show(tool)
            }
        }
    }

    private func show(_ tool: TalosTool) {
        var path = NavigationPath()
        if tool != .today && tool != .nutrition { path.append(Destination(tool: tool, day: talosDay())) }
        let tab = tool.tab
        paths[tab] = path
        // Reset view-based links before opening the external destination.
        revisions[tab] = UUID()
        selection = tab
    }

    private func resetForSession() {
        guard navigationSession != account.sessionID else { return }
        navigationSession = account.sessionID
        paths = [:]
        revisions = [:]
        selection = .today
    }
}

private struct TechniqueView: View {
    let requestSignIn: () -> Void
    @Environment(ClubAccount.self) private var account

    var body: some View {
        Group {
            if account.session?.user.role == "athlete" {
                TechniqueHistoryView(showsTools: true, requestSignIn: requestSignIn)
            } else {
                List {
                    importJump
                    importForm
                    outdoorCardio
                    guideLibrary(id: "technique-guide-library-link")
                    FieldTestLinks()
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
                    outdoorCardio.labelStyle(.iconOnly)
                    guideLibrary(id: "technique-guide-library-link").labelStyle(.iconOnly)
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

    private var outdoorCardio: some View {
        NavigationLink {
            OutdoorCardioView()
        } label: {
            Label {
                outdoorCardioText("cardio.title")
            } icon: { Image(systemName: "location") }
        }
        .accessibilityIdentifier("outdoor-cardio-link")
    }

    private func guideLibrary(id: String) -> some View {
        NavigationLink {
            ExerciseGuideLibraryView()
        } label: {
            Label { exerciseGuideText("guide.title") } icon: { Image(systemName: "books.vertical") }
        }
        .accessibilityIdentifier(id)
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
            NavigationLink {
                ExerciseGuideLibraryView()
            } label: {
                Label { exerciseGuideText("guide.title") } icon: { Image(systemName: "books.vertical") }
            }
            .accessibilityIdentifier("training-guide-library-link")
            if account.session?.user.role == "athlete" {
                NavigationLink {
                    TrainingWorkoutsView()
                } label: {
                    Label("training.workouts", systemImage: "list.bullet.clipboard")
                }
                NavigationLink {
                    AthleteRecordsView()
                } label: {
                    Label { athleteRecordText("records.title") } icon: { Image(systemName: "trophy") }
                }
                .accessibilityIdentifier("training-records-link")
                NavigationLink {
                    TrainingLoadView()
                } label: {
                    Label { trainingLoadText("load.title") } icon: { Image(systemName: "chart.bar.xaxis") }
                }
                .accessibilityIdentifier("training-load-link")
                AssistantLink(prompt: "assistant.trainingDraft")
            }
        }
        .navigationTitle("tab.training")
    }
}

private struct ProfileView: View {
    let requestSignIn: () -> Void
    @Environment(ClubAccount.self) private var account
    @AppStorage("app.language") private var language = "system"
    @AppStorage("app.appearance") private var appearance = "system"
    @State private var signOutError = false
    @State private var confirmErase = false
    /// The account the destructive confirmation was shown for.
    @State private var eraseSessionID: UUID?
    @State private var eraseStartError = false

    private var erasureNotice: LocalizedStringKey? {
        switch account.erasure {
        case .idle: nil
        case .pending, .interrupted: "profile.erasePending"
        case .rejected: "profile.eraseRejected"
        case .unconfirmed: "profile.eraseUnconfirmed"
        case .erased: "profile.eraseDone"
        }
    }

    var body: some View {
        List {
            Section("profile.account") {
                if let notice = erasureNotice {
                    Text(notice).foregroundStyle(.secondary)
                        .accessibilityIdentifier("profile-erase-status")
                    if account.erasurePending {
                        Button("profile.eraseRetry") { Task { await account.retryAthleteErasure() } }
                            .disabled(account.erasure != .interrupted)
                            .accessibilityIdentifier("profile-erase-retry")
                    }
                }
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
                            AthleteWeightView()
                        } label: {
                            Label { athleteWeightText("athleteWeight.title") } icon: { Image(systemName: "scalemass") }
                        }
                        .accessibilityIdentifier("profile-athlete-weight")
                        NavigationLink {
                            BodyMeasurementView()
                        } label: {
                            Label { bodyMeasurementText("bodyMeasurement.title") } icon: { Image(systemName: "ruler") }
                        }
                        .accessibilityIdentifier("profile-body-measurements")
                        NavigationLink {
                            AthleteDataExportView()
                        } label: {
                            Label { Text("export.title", tableName: "AthleteDataExport") } icon: { Image(systemName: "square.and.arrow.up") }
                        }
                        .accessibilityIdentifier("profile-export-data-link")
                        Button("profile.eraseData", role: .destructive) {
                            eraseSessionID = account.sessionID
                            confirmErase = true
                        }
                            .accessibilityIdentifier("profile-erase-athlete-data")
                        NavigationLink { PendingTechniqueJumpsView() } label: { jumpUploadText("jumpUpload.title") }
                        NavigationLink { PendingFieldMeasurementsView() } label: { fieldText("field.pendingTitle") }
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
                } else if !account.erasurePending {
                    Button("profile.signIn", action: requestSignIn)
                }
            }

            if account.session != nil {
                Section {
                    NavigationLink {
                        ClubLeaderboardView()
                    } label: {
                        Label { leaderboardText("leaderboard.title") } icon: { Image(systemName: "trophy") }
                    }
                    .accessibilityIdentifier("profile-leaderboard")
                    NavigationLink {
                        ClubTestSessionsView()
                    } label: {
                        Label { clubTestText("clubTest.title") } icon: { Image(systemName: "calendar") }
                    }
                    .accessibilityIdentifier("profile-club-test-sessions")
                    AssistantLink()
                        .accessibilityIdentifier("profile-assistant")
                }
            }

            Section("profile.preferences") {
                NavigationLink {
                    StarterPreferencesView(owner: account.session?.owner)
                        .id(account.session?.owner)
                } label: {
                    Label { Text("prefs.title", tableName: "StarterPreferences") } icon: { Image(systemName: "figure.walk") }
                }
                .accessibilityIdentifier("profile-starter-preferences")
                NavigationLink { PhoneDiagnosticsView() } label: {
                    Label { Text("diagnostic.title", tableName: "PhoneDiagnostics") } icon: { Image(systemName: "stethoscope") }
                }
                .accessibilityIdentifier("profile-diagnostics")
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
        .alert("profile.eraseTitle", isPresented: $confirmErase) {
            Button("profile.eraseConfirm", role: .destructive) {
                guard let id = eraseSessionID else { return }
                eraseSessionID = nil
                Task {
                    do { try await account.beginAthleteErasure(for: id) } catch { eraseStartError = true }
                }
            }
            .accessibilityIdentifier("profile-erase-confirm")
            Button("common.cancel", role: .cancel) {}
                .accessibilityIdentifier("profile-erase-cancel")
        } message: {
            Text("profile.eraseMessage")
        }
        .alert("profile.signOutError", isPresented: $signOutError) { Button("common.ok", role: .cancel) {} }
        .alert("profile.eraseStartError", isPresented: $eraseStartError) { Button("common.ok", role: .cancel) {} }
    }
}
