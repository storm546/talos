import PhotosUI
import SwiftUI
import TalosCore
import UIKit

@MainActor
struct PhoneDiagnosticsView: View {
    @MainActor private struct Capture: Identifiable {
        let id = UUID()
        let trial: PhoneDiagnosticTrial
        let rate: Int?
        let timing = DiagnosticTiming()
    }

    @Environment(\.locale) private var locale
    @State private var runs: [PhoneDiagnosticRun] = []
    @State private var selection: PhotosPickerItem?
    @State private var capture: Capture?
    @State private var captureInProgress: Capture?
    @State private var chosenTrial: PhoneDiagnosticTrial?
    @State private var fallback = false
    @State private var analysis: Task<Void, Never>?
    @State private var progress = 0.0
    @State private var count = ""
    @State private var issue: LocalizedStringKey?
    @State private var confirmingClear = false
    @State private var exports: [URL] = []

    private var completed: Set<Int> { Set(runs.filter(\.completesTrial).map(\.trial)) }
    private var trial: PhoneDiagnosticTrial? {
        chosenTrial ?? PhoneDiagnosticTrial.all.first { !completed.contains($0.id) }
    }
    private var squat: RecordedFormExercise? { RecordedFormAnalyzer.catalogue.first { $0.id == "squat" } }

    var body: some View {
        List {
            Section {
                ProgressView(value: Double(completed.count), total: 23) {
                    diagnosticText("diagnostic.progress \(completed.count)")
                }
                .accessibilityIdentifier("diagnostics-progress")
                diagnosticText("diagnostic.privacy").foregroundStyle(.secondary)
            }
            Section {
                Picker(selection: $chosenTrial) {
                    diagnosticText("diagnostic.next").tag(nil as PhoneDiagnosticTrial?)
                    ForEach(PhoneDiagnosticTrial.all) { choice in
                        trialTitle(choice).tag(Optional(choice))
                    }
                } label: { diagnosticText("diagnostic.select") }
                .accessibilityIdentifier("diagnostics-trial")
                .disabled(analysis != nil)
                if let trial {
                    trialTitle(trial).font(.headline)
                    if let rate = trial.plannedRate {
                        diagnosticText("diagnostic.jumpGuide")
                        if rate == 60 {
                            Toggle(isOn: $fallback) { diagnosticText("diagnostic.fallback") }
                        }
                        if let last = runs.last(where: { $0.trial == trial.id }), let observed = last.observedRate,
                           !last.completesTrial, last.outcome != .failed {
                            diagnosticText("diagnostic.wrongRate \(number(observed))")
                        }
                    } else {
                        diagnosticText("diagnostic.squatGuide")
                    }

                    if let pending = runs.last(where: {
                        $0.trial == trial.id && $0.appReps != nil && $0.humanReps == nil && $0.outcome == .measured
                    }) {
                        TextField(text: $count) { diagnosticText("diagnostic.count") }
                            .keyboardType(.numberPad)
                        Button { saveCount(pending) } label: { diagnosticText("diagnostic.saveCount") }
                    }
                    if analysis == nil {
                        #if TALOS_CAMERA
                        Button {
                            let request = Capture(trial: trial, rate: rate(for: trial))
                            captureInProgress = request
                            capture = request
                        } label: {
                            diagnosticText(trial.isJump ? "diagnostic.recordJump" : "diagnostic.liveSquat")
                        }
                        .disabled(!trial.isJump && squat == nil)
                        PhotosPicker(selection: $selection, matching: .videos) {
                            diagnosticText(trial.isJump ? "diagnostic.pickJump" : "diagnostic.pickSquat")
                        }
                        .disabled(!trial.isJump && squat == nil)
                        #else
                        diagnosticText("diagnostic.unavailable")
                        #endif
                    } else {
                        ProgressView(value: progress) { diagnosticText("diagnostic.analysing") }
                        Button("common.cancel", role: .cancel) { analysis?.cancel() }
                    }
                } else {
                    diagnosticText("diagnostic.complete")
                }
                if let issue { diagnosticText(issue).foregroundStyle(.secondary) }
            } header: {
                diagnosticText("diagnostic.trials")
            }

            Section {
                if runs.isEmpty {
                    diagnosticText("diagnostic.empty").foregroundStyle(.secondary)
                } else {
                    if !exports.isEmpty {
                        ShareLink(items: exports) { diagnosticText("diagnostic.share") }
                    }
                    Button(role: .destructive) { confirmingClear = true } label: {
                        diagnosticText("diagnostic.clear")
                    }
                    .disabled(analysis != nil)
                    ForEach(runs.reversed()) { run in
                        DisclosureGroup {
                            readings(run)
                        } label: {
                            VStack(alignment: .leading) {
                                diagnosticText("diagnostic.run \(run.trial)")
                                diagnosticText(LocalizedStringKey("diagnostic.result." + run.outcome.rawValue))
                                    .font(.subheadline).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            } header: { diagnosticText("diagnostic.history") }
        }
        .navigationTitle(diagnosticText("diagnostic.title"))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: load)
        .onChange(of: chosenTrial) { _, _ in fallback = false; count = ""; issue = nil }
        .onChange(of: trial?.id) { _, _ in fallback = false; count = "" }
        .onChange(of: selection) { _, item in
            if let item, let trial { analyse(trial, rate: rate(for: trial)) { try await item.loadTransferable(type: ImportedJumpMovie.self) } }
        }
        .onDisappear {
            if capture == nil { analysis?.cancel() }
        }
        .confirmationDialog(diagnosticText("diagnostic.clearTitle"), isPresented: $confirmingClear, titleVisibility: .visible) {
            Button(role: .destructive, action: clear) { diagnosticText("diagnostic.clear") }
        }
        #if TALOS_CAMERA
        .fullScreenCover(item: $capture, onDismiss: captureDismissed) { request in
            if let rate = request.rate {
                LiveJumpCameraView(instructions: diagnosticText("diagnostic.jumpGuide"), requiredRate: rate) { movie, _, _ in
                    captureInProgress = nil
                    analyse(request.trial, rate: rate) { movie }
                }
            } else if let squat {
                LiveFormView(exercise: squat, side: nil, diagnostics: request.timing) { result in
                    captureInProgress = nil
                    save(request.timing.summary(trial: request.trial, kind: .liveSquat, outcome: .measured,
                        targetRate: nil, observedRate: result.result.fps, quality: result.result.quality,
                        platform: platform, appReps: result.result.summary.repetitionCount))
                }
            }
        }
        #endif
        .privacySensitive()
    }

    private func trialTitle(_ trial: PhoneDiagnosticTrial) -> Text {
        if let rate = trial.plannedRate {
            let key: LocalizedStringKey = trial.direction == "front"
                ? "diagnostic.front \(trial.id) \(rate)" : "diagnostic.side \(trial.id) \(rate)"
            return diagnosticText(key)
        }
        return diagnosticText("diagnostic.squat \(trial.id - 20)")
    }

    @ViewBuilder private func readings(_ run: PhoneDiagnosticRun) -> some View {
        diagnosticText("diagnostic.wall \(number(run.elapsedMilliseconds / 1_000))")
        if let rate = run.observedRate { diagnosticText("diagnostic.fps \(number(rate))") }
        if let quality = run.quality { diagnosticText("diagnostic.quality \(quality.formatted(.percent.locale(locale)))") }
        if let decode = run.decode { diagnosticText("diagnostic.decode \(decode.count) \(number(decode.mean)) \(number(decode.p95))") }
        if let pose = run.pose { diagnosticText("diagnostic.pose \(pose.count) \(number(pose.mean)) \(number(pose.p95))") }
        if let skipped = run.skippedFrames { diagnosticText("diagnostic.skipped \(skipped)") }
        if let app = run.appReps { diagnosticText("diagnostic.appReps \(app)") }
        if let human = run.humanReps { diagnosticText("diagnostic.humanReps \(human)") }
    }

    private var platform: String {
        var information = utsname()
        let hardware = uname(&information) == 0 ? withUnsafeBytes(of: information.machine) { raw in
            String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self)
        } : UIDevice.current.model
        return "iOS " + UIDevice.current.systemVersion + " · " + hardware
    }

    private func number(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...2)).locale(locale))
    }

    private func rate(for trial: PhoneDiagnosticTrial) -> Int? {
        guard let rate = trial.plannedRate else { return nil }
        return rate == 60 && fallback ? 30 : rate
    }

    private func captureDismissed() {
        guard let request = captureInProgress else { return }
        captureInProgress = nil
        save(request.timing.summary(trial: request.trial, kind: request.trial.isJump ? .jump : .liveSquat,
            outcome: .cancelled, targetRate: request.rate, observedRate: nil, quality: nil, platform: platform, appReps: nil))
    }

    private func analyse(_ trial: PhoneDiagnosticTrial, rate: Int?,
                         load: @escaping @MainActor () async throws -> ImportedJumpMovie?) {
        guard analysis == nil else { return }
        issue = nil
        progress = 0
        let timing = DiagnosticTiming()
        let kind: PhoneDiagnosticRun.Kind = trial.isJump ? .jump : .recordedSquat
        analysis = Task {
            defer { analysis = nil; selection = nil }
            let report: @Sendable (Double) -> Void = { value in
                Task { @MainActor in progress = value }
            }
            do {
                guard let movie = try await load() else { throw RecordedJumpError.invalidClip }
                if trial.isJump {
                    let angle: RecordedJumpViewAngle = trial.direction == "front" ? .front : .side
                    let result = try await RecordedJumpAnalyzer.analyze(url: movie.url, test: "cmj", view: angle,
                                                                        diagnostics: timing, progress: report)
                    try Task.checkCancellation()
                    save(timing.summary(trial: trial, kind: kind, outcome: result.metrics.hasFlight ? .measured : .noFlight,
                        targetRate: rate, observedRate: result.metrics.fps, quality: result.metrics.quality,
                        platform: platform, appReps: nil))
                } else if let squat {
                    let result = try await RecordedFormAnalyzer.analyze(url: movie.url, exercise: squat, side: nil,
                                                                        diagnostics: timing, progress: report)
                    try Task.checkCancellation()
                    save(timing.summary(trial: trial, kind: kind, outcome: .measured, targetRate: nil,
                        observedRate: result.result.fps, quality: result.result.quality,
                        platform: platform, appReps: result.result.summary.repetitionCount))
                }
            } catch {
                let cancelled = Task.isCancelled || error is CancellationError
                save(timing.summary(trial: trial, kind: kind, outcome: cancelled ? .cancelled : .failed, targetRate: rate,
                    observedRate: nil, quality: nil, platform: platform, appReps: nil))
                if !cancelled { issue = "diagnostic.failed" }
            }
        }
    }

    private func saveCount(_ run: PhoneDiagnosticRun) {
        guard let value = Int(count.trimmingCharacters(in: .whitespacesAndNewlines)), value >= 0,
              let index = runs.firstIndex(where: { $0.id == run.id }) else {
            issue = "diagnostic.invalidCount"
            return
        }
        var updated = runs
        updated[index].humanReps = value
        if persist(updated) { count = "" }
    }

    private func save(_ run: PhoneDiagnosticRun) {
        _ = persist(Array((runs + [run]).suffix(200)))
    }

    private func load() {
        do {
            let file = try historyFile()
            let stored = try Data(contentsOf: file)
            runs = try JSONDecoder().decode([PhoneDiagnosticRun].self, from: stored)
            refreshExport()
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            runs = []
        } catch {
            issue = "diagnostic.storageFailed"
        }
    }

    private func persist(_ edited: [PhoneDiagnosticRun]) -> Bool {
        do {
            try JSONEncoder().encode(edited).write(to: historyFile(), options: [.atomic, .completeFileProtection])
            runs = edited
            issue = nil
            refreshExport()
            return true
        } catch {
            issue = "diagnostic.storageFailed"
            return false
        }
    }

    private func clear() {
        if persist([]) {
            exports = []
            try? FileManager.default.removeItem(at: exportDirectory)
        }
    }

    private func historyFile() throws -> URL {
        var directory = URL.applicationSupportDirectory.appendingPathComponent("TalosPhoneDiagnostics", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try directory.setResourceValues(values)
        return directory.appendingPathComponent("runs.json")
    }

    private var exportDirectory: URL {
        URL.cachesDirectory.appendingPathComponent("TalosPhoneDiagnostics", isDirectory: true)
    }

    private func refreshExport() {
        exports = []
        guard !runs.isEmpty else { return }
        do {
            try FileManager.default.createDirectory(at: exportDirectory, withIntermediateDirectories: true)
            let csv = exportDirectory.appendingPathComponent("talos-camera-diagnostics.csv")
            let summary = exportDirectory.appendingPathComponent("talos-camera-summary.txt")
            let jumps = completed.filter { $0 <= 20 }.count
            let sets = completed.count - jumps
            let details = runs.compactMap { run -> String? in
                guard let app = run.appReps, let human = run.humanReps else { return nil }
                return String(localized: "diagnostic.summaryCount \(run.trial - 20) \(app) \(human)",
                              table: "PhoneDiagnostics", locale: locale)
            }
            let heading = [
                String(localized: "diagnostic.title", table: "PhoneDiagnostics", locale: locale),
                platform,
                String(localized: "diagnostic.summaryJumps \(jumps)", table: "PhoneDiagnostics", locale: locale),
                String(localized: "diagnostic.summarySquats \(sets)", table: "PhoneDiagnostics", locale: locale)
            ]
            try Data(PhoneDiagnosticRun.csv(runs).utf8).write(to: csv, options: [.atomic, .completeFileProtection])
            try Data((heading + details).joined(separator: "\n").utf8)
                .write(to: summary, options: [.atomic, .completeFileProtection])
            exports = [csv, summary]
        } catch {
            issue = "diagnostic.exportFailed"
        }
    }
}

private func diagnosticText(_ key: LocalizedStringKey) -> Text { Text(key, tableName: "PhoneDiagnostics") }
