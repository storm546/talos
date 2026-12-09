import SwiftUI
import TalosCore

struct WorkoutTemplatesView: View {
    let session: ClubSession
    let sessionID: UUID
    let start: (WorkoutTemplate, [EffectiveDayPlan.PreviousSet]) throws -> Void

    @Environment(ClubAccount.self) private var account
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @State private var templates: [WorkoutTemplate]?
    @State private var loadFailed = false
    @State private var startFailed = false
    @State private var starting: Int?
    @State private var startTask: Task<Void, Never>?
    @State private var revision = 0

    var body: some View {
        List {
            if account.sessionID == sessionID {
                NavigationLink {
                    WorkoutProgramsView(session: session, sessionID: sessionID) { revision += 1 }
                } label: {
                    workoutTemplateText("programs.title")
                }
                .accessibilityIdentifier("workout-programs-link")
                if startFailed { workoutTemplateText("templates.startFailed").foregroundStyle(.secondary) }
                if let templates, !templates.isEmpty {
                    ForEach(templates) { template in
                        DisclosureGroup {
                            ForEach(Array(template.items.enumerated()), id: \.offset) { _, item in
                                exercise(item)
                            }
                            if template.canStart {
                                Button {
                                    begin(template)
                                } label: { workoutTemplateText("templates.start") }
                                .buttonStyle(.borderless)
                                .disabled(starting != nil)
                                .accessibilityIdentifier("workout-template-start-\(template.id)")
                                if starting == template.id { ProgressView() }
                            } else {
                                workoutTemplateText("templates.unavailable").foregroundStyle(.secondary)
                            }
                        } label: {
                            Text(verbatim: template.title)
                        }
                    }
                } else if templates != nil {
                    workoutTemplateText("templates.empty")
                } else if loadFailed {
                    workoutTemplateText("templates.loadFailed")
                    Button { revision += 1 } label: { workoutTemplateText("templates.retry") }
                } else {
                    ProgressView()
                }
            }
        }
        .navigationTitle(workoutTemplateText("templates.title"))
        .navigationBarTitleDisplayMode(.inline)
        .privacySensitive()
        .task(id: revision) { await load(revision) }
        .onDisappear { startTask?.cancel() }
    }

    private func exercise(_ item: WorkoutTemplate.Item) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if let name = item.exercise, !name.isEmpty {
                Text(verbatim: name)
            } else {
                workoutTemplateText("templates.missingExercise")
            }
            workoutTemplateText("templates.sets \(item.sets) \(item.reps)").foregroundStyle(.secondary)
            if let load = item.loadKg {
                let amount = load.formatted(.number.precision(.fractionLength(0...2)).locale(locale))
                workoutTemplateText("templates.load \(amount)").foregroundStyle(.secondary)
            }
            if let rest = item.restS {
                workoutTemplateText("templates.rest \(rest)").foregroundStyle(.secondary)
            }
            if let group = item.superset {
                workoutTemplateText("templates.superset \(group)").foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func load(_ selected: Int) async {
        guard account.sessionID == sessionID else { return }
        loadFailed = false
        do {
            let rows = try await ClubAPI(server: session.server).workoutTemplates(session: session)
            guard !Task.isCancelled, account.sessionID == sessionID, selected == revision else { return }
            templates = rows
        } catch {
            guard !Task.isCancelled, account.sessionID == sessionID, selected == revision else { return }
            if error as? ClubError == .http(401) { try? account.expire(sessionID) }
            loadFailed = true
        }
    }

    private func begin(_ template: WorkoutTemplate) {
        guard starting == nil, account.sessionID == sessionID else { return }
        startFailed = false
        starting = template.id
        startTask = Task {
            defer { starting = nil; startTask = nil }
            do {
                let api = ClubAPI(server: session.server)
                let recent = try await latestSets(api)
                guard !Task.isCancelled, account.sessionID == sessionID else { return }
                try start(template, recent)
                dismiss()
            } catch {
                guard !Task.isCancelled, account.sessionID == sessionID else { return }
                if error as? ClubError == .http(401) { try? account.expire(sessionID) }
                startFailed = true
            }
        }
    }

    private func latestSets(_ api: ClubAPI) async throws -> [EffectiveDayPlan.PreviousSet] {
        do {
            return try await api.recentStrengthSets(through: talosDay(), session: session)
        } catch ClubError.http(let status) where status == 401 || status == 403 {
            throw ClubError.http(status)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            return []
        }
    }
}

struct SaveWorkoutTemplateButton: View {
    let prescription: WorkoutTemplate.Prescription

    @Environment(ClubAccount.self) private var account
    @State private var saving = false
    @State private var saved = false
    @State private var failed = false

    var body: some View {
        if saved {
            workoutTemplateText("templates.saved")
        } else {
            Button(action: save) { workoutTemplateText("templates.save") }
                .disabled(saving)
                .accessibilityIdentifier("workout-template-save")
            if failed { workoutTemplateText("templates.saveFailed").foregroundStyle(.secondary) }
        }
    }

    private func save() {
        guard !saving, !saved, let session = account.session else { return }
        let sessionID = account.sessionID
        let checkingForExisting = failed
        saving = true
        failed = false
        Task {
            defer { saving = false }
            do {
                _ = try await ClubAPI(server: session.server).saveWorkoutTemplate(
                    prescription, checkingForExisting: checkingForExisting, session: session)
                guard account.sessionID == sessionID else { return }
                saved = true
            } catch {
                guard account.sessionID == sessionID else { return }
                if error as? ClubError == .http(401) { try? account.expire(sessionID) }
                failed = true
            }
        }
    }
}

func workoutTemplateText(_ key: LocalizedStringKey) -> Text {
    Text(key, tableName: "WorkoutTemplates")
}
