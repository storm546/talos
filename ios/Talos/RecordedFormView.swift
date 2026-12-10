import PhotosUI
import SwiftUI
import TalosCore

struct RecordedFormCatalogueView: View {
    @Environment(\.locale) private var locale
    @State private var search = ""
    @State private var showExperimental = false
    private let exercises = RecordedFormAnalyzer.catalogue

    var body: some View {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        let validated = exercises.filter { !$0.experimental && $0.matches(query) }
        let experimental = exercises.filter { $0.experimental && $0.matches(query) }
        List {
            if exercises.isEmpty {
                formText("recordedForm.unavailable")
            } else if validated.isEmpty && experimental.isEmpty {
                formText("recordedForm.noMatches")
            } else {
                if !validated.isEmpty {
                    Section {
                        ForEach(validated) { exerciseLink($0) }
                    } header: {
                        formText("recordedForm.validated")
                    }
                }
                if !experimental.isEmpty {
                    DisclosureGroup(isExpanded: $showExperimental) {
                        formText("recordedForm.experimentalNote").font(.footnote).foregroundStyle(.secondary)
                        ForEach(experimental) { exerciseLink($0) }
                    } label: { formText("recordedForm.experimental") }
                }
            }
        }
        .navigationTitle(formText("recordedForm.title"))
        .searchable(text: $search, prompt: formText("recordedForm.search"))
    }

    private func exerciseLink(_ exercise: RecordedFormExercise) -> some View {
        NavigationLink {
            RecordedFormView(exercise: exercise)
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: exercise.name(bulgarian: locale.language.languageCode?.identifier == "bg"))
                formText(exercise.isHold ? "recordedForm.hold" : "recordedForm.reps")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityIdentifier("recorded-form-\(exercise.id)")
    }
}

@MainActor
struct RecordedFormView: View {
    let exercise: RecordedFormExercise
    var workoutSetLabel: Text? = nil
    var applyWorkoutRepetitions: ((Int) throws -> Void)? = nil

    @Environment(\.locale) private var locale
    @Environment(ClubAccount.self) private var account
    @Environment(\.dismiss) private var dismiss
    @State private var side = "L"
    @State private var selected: PhotosPickerItem?
    @State private var analysis: RecordedFormAnalysis?
    @State private var task: Task<Void, Never>?
    @State private var upload: Task<Void, Never>?
    @State private var request: UUID?
    @State private var progress: Double?
    @State private var issue: Text?
    @State private var saved = false
    @State private var showingLive = false
    @State private var workoutIssue: LocalizedStringKey?

    private var bulgarian: Bool { locale.language.languageCode?.identifier == "bg" }

    var body: some View {
        Form {
            if task != nil {
                Section {
                    if let progress {
                        ProgressView(value: progress) { formText("recordedForm.analyzing") }
                    } else {
                        ProgressView { formText("recordedForm.importing") }
                    }
                    Button(role: .cancel, action: reset) { formText("recordedForm.cancel") }
                }
            } else if let analysis {
                resultSections(analysis)
            } else {
                setup
            }
        }
        .navigationTitle(Text(verbatim: exercise.name(bulgarian: bulgarian)))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if applyWorkoutRepetitions != nil {
                ToolbarItem(placement: .cancellationAction) {
                    Button("common.cancel") { dismiss() }
                }
            }
        }
        .onChange(of: selected) { _, item in
            if let item { analyze(item) }
        }
        #if TALOS_CAMERA
        .fullScreenCover(isPresented: $showingLive) {
            LiveFormView(exercise: exercise, side: exercise.sided ? side : nil) { live in
                analysis = live
                issue = nil
            }
        }
        #endif
        .onDisappear {
            if !showingLive { reset() }
        }
    }

    @ViewBuilder
    private var setup: some View {
        Section {
            if let workoutSetLabel { workoutSetLabel.font(.headline) }
            if exercise.sided {
                Picker(selection: $side) {
                    techniqueText("technique.left").tag("L")
                    techniqueText("technique.right").tag("R")
                } label: { formText("recordedForm.side") }
            }
            switch exercise.view {
            case "front": techniqueText("technique.front")
            case "side": techniqueText("technique.side")
            default: formText("recordedForm.eitherView")
            }
            Text(verbatim: bulgarian ? exercise.setupBg : exercise.setupEn)
            ExerciseGuideLink(names: [exercise.nameEn] + exercise.catalogue)
            if exercise.experimental {
                Text(verbatim: (bulgarian ? exercise.reasonBg : exercise.reasonEn) ?? "")
                    .foregroundStyle(.secondary)
            }
        }
        Section {
            #if TALOS_CAMERA
            Button { showingLive = true } label: {
                Label { liveFormText("liveForm.open") } icon: { Image(systemName: "video") }
            }
            .accessibilityIdentifier("live-form-open")
            #endif
            PhotosPicker(selection: $selected, matching: .videos, preferredItemEncoding: .current) {
                Label { formText("recordedForm.choose") } icon: { Image(systemName: "photo.on.rectangle") }
            }
            .accessibilityIdentifier("recorded-form-video-picker")
            if let issue { issue.foregroundStyle(.secondary) }
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                formText("recordedForm.clipLimit")
                formText("recordedForm.privacy")
            }
        }
    }

    @ViewBuilder
    private func resultSections(_ analysis: RecordedFormAnalysis) -> some View {
        let result = analysis.result
        Section {
            if exercise.isHold {
                measurement(techniqueText("technique.hold"), result.summary.holdMs.map { Double($0) / 1000 }, "s")
                measurement(techniqueText("technique.inBand"), result.summary.inBandMs.map { Double($0) / 1000 }, "s")
            } else {
                LabeledContent { Text(result.summary.repetitionCount, format: .number) }
                    label: { techniqueText("technique.complete") }
                LabeledContent { Text(result.summary.partialCount, format: .number) }
                    label: { techniqueText("technique.partial") }
                LabeledContent { Text(result.summary.unclearCount, format: .number) }
                    label: { techniqueText("technique.unclear") }
            }
        } header: {
            techniqueText("technique.result")
        } footer: {
            HStack {
                techniqueText(analysis.source == .live ? "technique.live" : "technique.video")
                Text(verbatim: "·")
                techniqueText(result.view == "front" ? "technique.front" : "technique.side")
                if let side = result.side {
                    Text(verbatim: "·")
                    techniqueText(side == "L" ? "technique.left" : "technique.right")
                }
            }
        }

        if exercise.experimental || !result.warnings.isEmpty {
            Section {
                if exercise.experimental { formText("recordedForm.experimentalNote") }
                ForEach(result.warnings, id: \.self) { warning in
                    techniqueText(warningLabel(warning))
                }
            }
        }

        if !result.repetitions.isEmpty {
            Section {
                ForEach(result.repetitions) { repetition in
                    DisclosureGroup {
                        repetitionDetail(repetition)
                    } label: {
                        LabeledContent {
                            techniqueText(repStatus(repetition.status)).foregroundStyle(.secondary)
                        } label: { techniqueText("technique.rep \(repetition.index)") }
                    }
                }
            } header: { formText("recordedForm.reps") }
        }

        if let applyWorkoutRepetitions {
            Section {
                if let workoutSetLabel { workoutSetLabel.font(.headline) }
                if let count = analysis.reviewedRepetitions(for: exercise) {
                    Button {
                        do { try applyWorkoutRepetitions(count) }
                        catch StrengthWorkoutJournal.JournalError.draftChanged { workoutIssue = "workoutForm.stale" }
                        catch StrengthWorkoutJournal.JournalError.wrongAccount { workoutIssue = "workoutForm.stale" }
                        catch { workoutIssue = "workoutForm.storageFailed" }
                    } label: {
                        if count == 1 { workoutFormText("workoutForm.useOne") }
                        else { workoutFormText("workoutForm.use \(count)") }
                    }
                    .accessibilityIdentifier("workout-form-use-reps")
                    .disabled(workoutIssue == "workoutForm.stale")
                } else {
                    workoutFormText("workoutForm.noCount").foregroundStyle(.secondary)
                }
                if let workoutIssue { workoutFormText(workoutIssue).foregroundStyle(.secondary) }
            } footer: {
                workoutFormText("workoutForm.reviewNote")
            }
        }

        Section {
            if saved {
                Label { formText("recordedForm.saved") } icon: { Image(systemName: "checkmark.circle") }
                let exerciseName = exercise.name(bulgarian: bulgarian)
                let day = Date().formatted(.dateTime.day().month(.wide).year().locale(locale))
                AssistantLink(prompt: "assistant.formDraft \(exerciseName) \(day)")
            } else if result.repetitions.count > 100 {
                formText("recordedForm.tooManyReps")
            } else if account.session?.user.role == "athlete" {
                if upload != nil {
                    ProgressView { formText("recordedForm.saving") }
                } else {
                    Button { save(analysis) } label: { formText("recordedForm.save") }
                }
            } else {
                formText("recordedForm.signInToSave").foregroundStyle(.secondary)
            }
            if let issue { issue.foregroundStyle(.secondary) }
            Button(action: reset) {
                if analysis.source == .live { liveFormText("liveForm.anotherSet") }
                else { formText("recordedForm.anotherClip") }
            }
            .disabled(upload != nil)
        } footer: {
            if analysis.source == .live { liveFormText("liveForm.privacy") }
            else { formText("recordedForm.privacy") }
        }
    }

    @ViewBuilder
    private func repetitionDetail(_ rep: FormHistoryEntry.Repetition) -> some View {
        ForEach(rep.reasons, id: \.self) { reason in techniqueText(repReason(reason)) }
        if let checks = rep.checks {
            ForEach(exercise.checks) { check in
                measurement(Text(verbatim: bulgarian ? check.labelBg : check.labelEn), checks[check.id] ?? nil, check.unit)
            }
        } else {
            measurement(techniqueText("technique.depth"), rep.depth, "°")
            measurement(techniqueText("technique.peakLeft"), rep.kneeFlexionPeakL, "°")
            measurement(techniqueText("technique.peakRight"), rep.kneeFlexionPeakR, "°")
            measurement(techniqueText("technique.fppaLeft"), rep.fppaL, "°")
            measurement(techniqueText("technique.fppaRight"), rep.fppaR, "°")
            measurement(techniqueText("technique.asymmetry"), rep.flexionAsymmetryPct, "%")
        }
        measurement(techniqueText("technique.descent"), rep.descentTimeMs, "ms")
        measurement(techniqueText("technique.ascent"), rep.ascentTimeMs, "ms")
    }

    @ViewBuilder
    private func measurement(_ label: Text, _ value: Double?, _ unit: String) -> some View {
        if let value {
            LabeledContent {
                techniqueMeasurement(value, unit: unit, locale: locale).monospacedDigit()
            } label: { label }
        }
    }

    private func analyze(_ item: PhotosPickerItem) {
        guard task == nil else { return }
        let id = UUID()
        let chosenSide = exercise.sided ? side : nil
        request = id
        progress = nil
        issue = nil
        task = Task {
            defer {
                if request == id {
                    request = nil
                    task = nil
                    progress = nil
                    selected = nil
                }
            }
            do {
                let movie = try await item.loadTransferable(type: ImportedJumpMovie.self)
                try Task.checkCancellation()
                guard request == id else { return }
                guard let movie else {
                    issue = formText("recordedForm.importFailed")
                    return
                }
                // The reader needs the protected temporary file for the entire analysis.
                defer { withExtendedLifetime(movie) {} }
                progress = 0
                let output = try await RecordedFormAnalyzer.analyze(url: movie.url, exercise: exercise, side: chosenSide) { fraction in
                    Task { @MainActor in
                        guard request == id, fraction.isFinite else { return }
                        progress = max(progress ?? 0, min(1, max(0, fraction)))
                    }
                }
                try Task.checkCancellation()
                guard request == id else { return }
                analysis = output
            } catch {
                guard !Task.isCancelled, request == id else { return }
                issue = problem(error, imported: progress != nil)
            }
        }
    }

    private func save(_ analysis: RecordedFormAnalysis) {
        guard upload == nil, !saved, let session = account.session, session.user.role == "athlete" else { return }
        let sessionID = account.sessionID
        issue = nil
        upload = Task {
            struct Receipt: Decodable { let id: Int }
            defer { upload = nil }
            do {
                let receipt: Receipt = try await ClubAPI(server: session.server).request(
                    "/api/form", method: "POST", token: session.token, body: analysis.uploadBody()
                )
                try Task.checkCancellation()
                guard account.sessionID == sessionID else { return }
                guard receipt.id > 0 else { throw ClubError.invalidResponse }
                saved = true
            } catch {
                guard !Task.isCancelled, account.sessionID == sessionID else { return }
                switch error as? ClubError {
                case .http(401): try? account.expire(sessionID)
                case .http(403): issue = formText("recordedForm.saveDenied")
                default: issue = formText("recordedForm.saveFailed")
                }
            }
        }
    }

    private func reset() {
        request = nil
        task?.cancel()
        upload?.cancel()
        task = nil
        upload = nil
        selected = nil
        progress = nil
        issue = nil
        analysis = nil
        saved = false
        workoutIssue = nil
    }

    private func problem(_ error: Error, imported: Bool) -> Text {
        if error as? RecordedFormError == .clipTooLong { return formText("recordedForm.clipLimit") }
        switch error as? RecordedJumpError {
        case .unavailable: return formText("recordedForm.unavailable")
        case .noVideoTrack: return Text("jumpCapture.noVideo", tableName: "JumpCapture")
        case .invalidClip: return Text("jumpCapture.invalid", tableName: "JumpCapture")
        case .unsupportedTiming: return Text("jumpCapture.timing", tableName: "JumpCapture")
        case .unsupportedOrientation: return Text("jumpCapture.orientation", tableName: "JumpCapture")
        case .noPerson: return Text("jumpCapture.noPerson", tableName: "JumpCapture")
        case .analysisUnavailable: return formText("recordedForm.failed")
        case nil: return formText(imported ? "recordedForm.failed" : "recordedForm.importFailed")
        }
    }

}

private func formText(_ key: LocalizedStringKey) -> Text {
    Text(key, tableName: "RecordedForm")
}

func workoutFormText(_ key: LocalizedStringKey) -> Text { Text(key, tableName: "WorkoutForm") }
