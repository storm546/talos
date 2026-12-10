import SwiftUI
import TalosCore

struct WorkoutProgramsView: View {
    let session: ClubSession
    let sessionID: UUID
    let onAdopt: () -> Void

    @Environment(ClubAccount.self) private var account
    @Environment(\.locale) private var locale
    @State private var programs: [WorkoutProgram]?
    @State private var failed = false
    @State private var revision = 0

    private var bulgarian: Bool { locale.language.languageCode?.identifier == "bg" }

    var body: some View {
        List {
            if account.sessionID == sessionID {
                if let programs {
                    if programs.isEmpty { workoutTemplateText("programs.empty") }
                    ForEach(programs) { program in
                        NavigationLink {
                            WorkoutProgramDetail(program: program, session: session, sessionID: sessionID, onAdopt: onAdopt)
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(verbatim: bulgarian ? program.titleBg : program.titleEn).font(.headline)
                                workoutTemplateText("programs.daysPerWeek \(program.perWeek)").foregroundStyle(.secondary)
                            }
                        }
                        .accessibilityIdentifier("workout-program-\(program.key)")
                    }
                } else if failed {
                    workoutTemplateText("programs.loadFailed")
                    Button { revision += 1 } label: { workoutTemplateText("templates.retry") }
                } else {
                    ProgressView()
                }
            }
        }
        .navigationTitle(workoutTemplateText("programs.title"))
        .navigationBarTitleDisplayMode(.inline)
        .task(id: revision) { await load(revision) }
    }

    private func load(_ selected: Int) async {
        guard account.sessionID == sessionID else { return }
        failed = false
        do {
            let rows = try await ClubAPI(server: session.server).workoutPrograms(session: session)
            guard !Task.isCancelled, account.sessionID == sessionID, revision == selected else { return }
            programs = rows
        } catch {
            guard !Task.isCancelled, account.sessionID == sessionID, revision == selected else { return }
            if error as? ClubError == .http(401) { try? account.expire(sessionID) }
            failed = true
        }
    }
}

private struct WorkoutProgramDetail: View {
    let program: WorkoutProgram
    let session: ClubSession
    let sessionID: UUID
    let onAdopt: () -> Void

    @Environment(ClubAccount.self) private var account
    @Environment(\.locale) private var locale
    @State private var adopting = false
    @State private var receipt: WorkoutProgram.Adoption?
    @State private var failed = false

    private var bulgarian: Bool { locale.language.languageCode?.identifier == "bg" }

    var body: some View {
        List {
            if account.sessionID == sessionID {
                Section {
                    Text(verbatim: bulgarian ? program.noteBg : program.noteEn)
                    Button(action: adopt) { workoutTemplateText("programs.adopt") }
                        .disabled(adopting || receipt != nil)
                        .accessibilityIdentifier("workout-program-adopt")
                    if let receipt {
                        if receipt.created.isEmpty {
                            workoutTemplateText("programs.noAdded")
                        } else {
                            workoutTemplateText("programs.added \(receipt.created.count)")
                        }
                        if !receipt.missingExercises.isEmpty {
                            workoutTemplateText("programs.missing").foregroundStyle(.secondary)
                            Text(verbatim: receipt.missingExercises.formatted(.list(type: .and).locale(locale)))
                        }
                    }
                    if failed { workoutTemplateText("programs.adoptFailed").foregroundStyle(.secondary) }
                }
                ForEach(Array(program.days.enumerated()), id: \.offset) { _, day in
                    Section {
                        ForEach(Array(day.items.enumerated()), id: \.offset) { _, item in
                            VStack(alignment: .leading, spacing: 4) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(verbatim: bulgarian ? item.exercise : item.exerciseEn)
                                    if item.hold {
                                        workoutTemplateText("programs.holds \(item.sets)")
                                    } else {
                                        workoutTemplateText("templates.sets \(item.sets) \(item.reps)")
                                    }
                                    workoutTemplateText("templates.rest \(item.restS)")
                                }
                                .accessibilityElement(children: .combine)
                                ExerciseGuideLink(names: [item.exercise, item.exerciseEn])
                            }
                        }
                    } header: {
                        Text(verbatim: bulgarian ? day.name : day.nameEn)
                    }
                }
            }
        }
        .navigationTitle(bulgarian ? program.titleBg : program.titleEn)
        .navigationBarTitleDisplayMode(.inline)
    }

    private func adopt() {
        guard !adopting, receipt == nil, account.sessionID == sessionID else { return }
        adopting = true
        failed = false
        Task {
            defer { adopting = false }
            do {
                let result = try await ClubAPI(server: session.server).adoptWorkoutProgram(program, session: session)
                guard account.sessionID == sessionID else { return }
                receipt = result
                onAdopt()
            } catch {
                guard account.sessionID == sessionID else { return }
                if error as? ClubError == .http(401) { try? account.expire(sessionID) }
                failed = true
            }
        }
    }
}
