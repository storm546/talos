import AVFoundation
import CoreMedia
import CoreTransferable
import Foundation
import PhotosUI
import SwiftUI
import TalosCore
import UniformTypeIdentifiers

final class ImportedJumpMovie: Transferable, Sendable {
    let url: URL
    private let directory: URL

    private init(directory: URL, fileExtension: String) {
        self.directory = directory
        url = directory.appendingPathComponent("jump").appendingPathExtension(fileExtension)
    }

    deinit {
        try? FileManager.default.removeItem(at: directory)
    }

    static func makeTemporary(fileExtension: String) throws -> ImportedJumpMovie {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("TalosJump-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false,
                                                attributes: [.protectionKey: FileProtectionType.complete])
        return ImportedJumpMovie(directory: directory, fileExtension: fileExtension)
    }

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .movie) { incoming in
            try Task.checkCancellation()
            let file = incoming.file
            let clip = try makeTemporary(fileExtension: file.pathExtension.isEmpty ? "mov" : file.pathExtension)
            try FileManager.default.copyItem(at: file, to: clip.url)
            try FileManager.default.setAttributes([.protectionKey: FileProtectionType.complete],
                                                  ofItemAtPath: clip.url.path)
            try Task.checkCancellation()
            return clip
        }
    }
}

@MainActor
struct RecordedJumpView: View {
    let clubSession: ClubTestSession?
    let saveReadiness: ((RecordedJumpAnalysis, ReadinessJumpObservation?) throws -> Void)?

    private enum Test: String, CaseIterable, Identifiable {
        case cmj
        case dropJump = "drop_jump"

        var id: String { rawValue }
        var title: LocalizedStringKey { self == .cmj ? "technique.cmj" : "technique.dropJump" }
        var instructions: LocalizedStringKey { self == .cmj ? "jumpCapture.setupCMJ" : "jumpCapture.setupDrop" }
    }

    @Environment(\.locale) private var locale
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(ClubAccount.self) private var account
    @State private var test = Test.cmj
    @State private var angle = RecordedJumpViewAngle.auto
    @State private var selected: PhotosPickerItem?
    @State private var clip: ImportedJumpMovie?
    @State private var result: RecordedJumpAnalysis?
    @State private var request: UUID?
    @State private var task: Task<Void, Never>?
    @State private var progress: Double?
    @State private var issue: LocalizedStringKey?
    @State private var reviewing = false
    @State private var showingCamera = false
    @State private var recordingStartedAt: ReadinessJumpObservation?
    @State private var queuedResult = false
    @State private var clubSessionUnavailable = false

    init(clubSession: ClubTestSession? = nil,
         saveReadiness: ((RecordedJumpAnalysis, ReadinessJumpObservation?) throws -> Void)? = nil) {
        self.clubSession = clubSession
        self.saveReadiness = saveReadiness
        _test = State(initialValue: clubSession.flatMap { Test(rawValue: $0.test) } ?? .cmj)
    }

    var body: some View {
        Form {
            if let clubSession {
                Section {
                    if clubSessionUnavailable {
                        clubTestText("clubTest.unavailable").foregroundStyle(.secondary)
                    } else {
                        Text(verbatim: clubSession.title).font(.headline)
                        Text(clubSession.startsAt, format: .dateTime.day().month().hour().minute().locale(locale))
                    }
                }
            }
            if task != nil {
                Section {
                    if let progress {
                        ProgressView(value: progress) { jumpText("jumpCapture.analyzing") }
                    } else {
                        ProgressView { jumpText("jumpCapture.importing") }
                    }
                    Button(role: .cancel, action: reset) { jumpText("jumpCapture.cancel") }
                }
            } else if let result {
                resultSections(result)
            } else {
                setup
            }
        }
        .navigationTitle(jumpText("jumpCapture.title"))
        .toolbar {
            if saveReadiness != nil {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .cancel) {
                        reset()
                        dismiss()
                    } label: { readinessJumpText("readinessJump.cancel") }
                }
            }
        }
        .onChange(of: selected) { _, item in
            if let item { analyze(item) }
        }
        .task(id: scenePhase) {
            if scenePhase == .active { await verifyClubSession() }
        }
        .sheet(isPresented: $reviewing) {
            if let clip, let result {
                NavigationStack {
                    RecordedJumpFrameReview(clip: clip, recorded: result) { reviewed in
                        self.result = reviewed
                    }
                }
            }
        }
        .fullScreenCover(isPresented: $showingCamera) {
            LiveJumpCameraView(instructions: jumpText(test.instructions)) { movie, rate, startedAt in
                analyze(expectedRate: rate, startedAt: startedAt) { movie }
            }
        }
        .onDisappear {
            if !showingCamera { reset() }
        }
    }

    @ViewBuilder
    private var setup: some View {
        if RecordedJumpAnalyzer.isAvailable {
            Section {
                if saveReadiness == nil, clubSession == nil {
                    Picker(selection: $test) {
                        ForEach(Test.allCases) { choice in
                            jumpTechniqueText(choice.title).tag(choice)
                        }
                    } label: { jumpText("jumpCapture.test") }
                }
                Picker(selection: $angle) {
                    jumpText("jumpCapture.autoAngle").tag(RecordedJumpViewAngle.auto)
                    jumpTechniqueText("technique.front").tag(RecordedJumpViewAngle.front)
                    jumpTechniqueText("technique.side").tag(RecordedJumpViewAngle.side)
                } label: { jumpText("jumpCapture.angle") }
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    jumpText(test.instructions)
                    jumpText("jumpCapture.framing")
                }
            }
            Section {
                Button { showingCamera = true } label: {
                    Label { jumpText("jumpCapture.camera.open") } icon: { Image(systemName: "video") }
                }
                .accessibilityIdentifier("jump-camera-open")
                PhotosPicker(selection: $selected, matching: .videos, preferredItemEncoding: .current) {
                    Label { jumpText("jumpCapture.choose") } icon: { Image(systemName: "photo.on.rectangle") }
                }
                .accessibilityIdentifier("recorded-jump-video-picker")
                if let issue {
                    jumpText(issue).foregroundStyle(.secondary)
                }
            } footer: {
                jumpText("jumpCapture.privacy")
            }
        } else {
            Section { jumpText("jumpCapture.unavailable").foregroundStyle(.secondary) }
        }
    }

    @ViewBuilder
    private func resultSections(_ analysis: RecordedJumpAnalysis) -> some View {
        let measures = analysis.metrics
        let warnings = Array(Set(measures.warnings.filter { $0 != "no_flight_detected" })).sorted()
        Section {
            if measures.hasFlight {
                jumpReading(jumpTechniqueText("technique.height"), measures.jumpHeightCm, unit: .centimetres)
                jumpReading(jumpTechniqueText("technique.flight"), measures.flightTimeMs, unit: .milliseconds)
                if let first = analysis.flightTimeMinMs, let last = analysis.flightTimeMaxMs, first < last {
                    LabeledContent {
                        jumpText("jumpCapture.timingRange \(first) \(last)").monospacedDigit()
                    } label: { jumpText("jumpCapture.timingRangeLabel") }
                }
                if let takeoff = analysis.takeoffMs {
                    LabeledContent {
                        timestamp(takeoff, times: analysis.timestampsMs, locale: locale)
                    } label: { jumpText("jumpCapture.takeoff") }
                }
                if let landing = analysis.contactMs {
                    LabeledContent {
                        timestamp(landing, times: analysis.timestampsMs, locale: locale)
                    } label: { jumpText("jumpCapture.landing") }
                }
            } else {
                jumpTechniqueText("technique.warning.noFlight").font(.headline)
            }
            jumpReading(jumpTechniqueText("technique.rate"), measures.fps, unit: .framesPerSecond)
        } header: {
            jumpTechniqueText(Test(rawValue: measures.test)?.title ?? "technique.jump")
        }

        if !warnings.isEmpty || analysis.truncated {
            Section {
                ForEach(warnings, id: \.self) { warning in
                    jumpTechniqueText(warningTitle(warning))
                }
                if analysis.truncated { jumpText("jumpCapture.truncated") }
            } header: { jumpText("jumpCapture.warnings") }
        }
        if measures.hasFlight {
            if measures.kneeFlexionContactL != nil || measures.kneeFlexionContactR != nil ||
                measures.kneeFlexionPeakL != nil || measures.kneeFlexionPeakR != nil ||
                measures.fppaPeakL != nil || measures.fppaPeakR != nil {
                Section {
                    jumpReading(jumpTechniqueText("technique.contactLeft"), measures.kneeFlexionContactL, unit: .degrees)
                    jumpReading(jumpTechniqueText("technique.contactRight"), measures.kneeFlexionContactR, unit: .degrees)
                    jumpReading(jumpTechniqueText("technique.peakLeft"), measures.kneeFlexionPeakL, unit: .degrees)
                    jumpReading(jumpTechniqueText("technique.peakRight"), measures.kneeFlexionPeakR, unit: .degrees)
                    jumpReading(jumpTechniqueText("technique.fppaLeft"), measures.fppaPeakL, unit: .degrees)
                    jumpReading(jumpTechniqueText("technique.fppaRight"), measures.fppaPeakR, unit: .degrees)
                    if (measures.kneeFlexionContactL ?? 0) >= 30 || (measures.kneeFlexionContactR ?? 0) >= 30 {
                        jumpText("jumpCapture.bentLanding").foregroundStyle(.secondary)
                    }
                } header: { jumpText("jumpCapture.knees") }
            }
            Section {
                jumpReading(jumpTechniqueText("technique.kneeAnkle"), measures.kneeAnkleRatio, unit: .ratio)
                jumpReading(jumpTechniqueText("technique.asymmetry"), measures.flexionAsymmetryPct, unit: .percent)
                jumpReading(jumpText("jumpCapture.quality"), measures.quality * 100, unit: .percent)
            } header: { jumpText("jumpCapture.tracking") }
        }

        if let saveReadiness, measures.hasFlight {
            let time = observation(for: analysis)
            Section {
                Button {
                    do {
                        try saveReadiness(analysis, time)
                        reset()
                        dismiss()
                    } catch {
                        issue = "readinessJump.localSaveFailed"
                    }
                } label: { readinessJumpText("readinessJump.save") }
                .accessibilityIdentifier("readiness-jump-save")
                if let issue { readinessJumpText(issue).foregroundStyle(.secondary) }
            } footer: {
                if time == nil {
                    readinessJumpText("readinessJump.unknownNote")
                } else if !measures.warnings.isEmpty {
                    readinessJumpText("readinessJump.warningNote")
                }
            }
        }

        if saveReadiness == nil, measures.hasFlight, account.session?.user.role == "athlete" {
            Section {
                TechniqueJumpUploadActions(source: .result(analysis.metricsJSON,
                    clubSessionUnavailable ? nil : clubSession, onQueued: { queuedResult = true }))
            } footer: {
                jumpUploadText("jumpUpload.privacy")
            }
        }

        Section {
            if !queuedResult, clip != nil, analysis.timestampsMs.count >= 2 {
                Button {
                    reviewing = true
                } label: { jumpText("jumpCapture.frames") }
            }
            Button(action: reset) { jumpText("jumpCapture.anotherClip") }
            Button {
                reset()
                dismiss()
            } label: { jumpText("jumpCapture.done") }
        }
    }

    private enum Unit {
        case centimetres, milliseconds, framesPerSecond, degrees, percent, ratio
    }

    @ViewBuilder
    private func jumpReading(_ title: Text, _ value: Double?, unit: Unit) -> some View {
        if let value, value.isFinite {
            let number = value.formatted(.number.precision(.fractionLength(0...2)).locale(locale))
            LabeledContent {
                reading(number, unit: unit).monospacedDigit()
            } label: { title }
        }
    }

    private func reading(_ value: String, unit: Unit) -> Text {
        switch unit {
        case .centimetres: jumpTechniqueText("technique.units.cm \(value)")
        case .milliseconds: jumpTechniqueText("technique.units.ms \(value)")
        case .framesPerSecond: jumpTechniqueText("technique.units.fps \(value)")
        case .degrees: Text(verbatim: value + "°")
        case .percent: Text(verbatim: value + "%")
        case .ratio: Text(verbatim: value)
        }
    }

    private func analyze(_ item: PhotosPickerItem) {
        analyze { try await item.loadTransferable(type: ImportedJumpMovie.self) }
    }

    private func analyze(expectedRate: Int? = nil, startedAt: ReadinessJumpObservation? = nil,
                         load: @escaping @MainActor () async throws -> ImportedJumpMovie?) {
        guard RecordedJumpAnalyzer.isAvailable, task == nil else { return }
        let id = UUID()
        let chosenTest = test.rawValue
        let chosenAngle = angle
        request = id
        progress = nil
        issue = nil
        task = Task {
            defer {
                if request == id {
                    request = nil
                    task = nil
                    selected = nil
                    progress = nil
                }
            }

            do {
                let movie = try await load()
                try Task.checkCancellation()
                guard request == id else { return }
                guard let imported = movie else {
                    issue = "jumpCapture.importFailed"
                    return
                }
                progress = 0
                let analysis = try await RecordedJumpAnalyzer.analyze(
                    url: imported.url, test: chosenTest, view: chosenAngle
                ) { fraction in
                    Task { @MainActor in
                        guard request == id, fraction.isFinite else { return }
                        progress = max(progress ?? 0, min(1, max(0, fraction)))
                    }
                }
                try Task.checkCancellation()
                guard request == id else { return }
                if let expectedRate,
                   !JumpCaptureTiming.matches(analysis.sampleTimes, duration: analysis.duration, rate: expectedRate) {
                    issue = "jumpCapture.camera.timing"
                    return
                }
                clip = imported
                recordingStartedAt = startedAt
                result = analysis
            } catch {
                guard !Task.isCancelled, request == id else { return }
                issue = problem(error, imported: progress != nil)
            }
        }
    }

    private func reset() {
        request = nil
        task?.cancel()
        task = nil
        reviewing = false
        selected = nil
        clip = nil
        result = nil
        recordingStartedAt = nil
        queuedResult = false
        progress = nil
        issue = nil
    }

    private func observation(for analysis: RecordedJumpAnalysis) -> ReadinessJumpObservation? {
        guard let recordingStartedAt, let takeoff = analysis.takeoffMs else { return nil }
        return ReadinessJumpObservation(date: recordingStartedAt.date.addingTimeInterval(Double(takeoff) / 1_000),
                                        timeZone: recordingStartedAt.timeZone)
    }

    private func verifyClubSession() async {
        guard let clubSession, !clubSessionUnavailable, let session = account.session,
              session.user.role == "athlete" else { return }
        let owner = account.sessionID
        do {
            let rows = try await ClubAPI(server: session.server).clubTestSessions(from: clubSession.startsAt, session: session)
            guard !Task.isCancelled, account.sessionID == owner else { return }
            let fresh = rows.first(where: { $0.id == clubSession.id })
            clubSessionUnavailable = fresh?.cancelled != false || fresh?.test != clubSession.test
        } catch {
            guard !Task.isCancelled, account.sessionID == owner else { return }
            if error as? ClubError == .http(401) { try? account.expire(owner) }
        }
    }

    private func problem(_ error: Error, imported: Bool) -> LocalizedStringKey {
        switch error as? RecordedJumpError {
        case .unavailable: "jumpCapture.unavailable"
        case .noVideoTrack: "jumpCapture.noVideo"
        case .unsupportedTiming: "jumpCapture.timing"
        case .unsupportedOrientation: "jumpCapture.orientation"
        case .noPerson: "jumpCapture.noPerson"
        case .invalidClip: "jumpCapture.invalid"
        case .analysisUnavailable: "jumpCapture.failed"
        case nil: imported ? "jumpCapture.failed" : "jumpCapture.importFailed"
        }
    }
}

@MainActor
private struct RecordedJumpFrameReview: View {
    private struct Frame {
        let index: Int
        let image: CGImage
    }

    let clip: ImportedJumpMovie
    let recorded: RecordedJumpAnalysis
    let onApply: (RecordedJumpAnalysis) -> Void
    private let times: [Int64]
    private let usesSuggestion: Bool

    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @State private var index: Int
    @State private var takeoff: Int64?
    @State private var landing: Int64?
    @State private var frame: Frame?
    @State private var failedFrame: Int?
    @State private var applying: Task<Void, Never>?
    @State private var applyFailed = false

    init(clip: ImportedJumpMovie, recorded: RecordedJumpAnalysis,
         onApply: @escaping (RecordedJumpAnalysis) -> Void) {
        self.clip = clip
        self.recorded = recorded
        self.onApply = onApply
        let times = recorded.timestampsMs
        self.times = times
        func nearest(_ event: Int64?) -> Int64? {
            guard let event else { return nil }
            return times.min { abs($0 - event) < abs($1 - event) }
        }
        let suggested = !recorded.metrics.hasFlight &&
            recorded.suggestedTakeoffMs != nil && recorded.suggestedLandingMs != nil
        usesSuggestion = suggested
        let startingTakeoff = nearest(suggested ? recorded.suggestedTakeoffMs : recorded.takeoffMs)
        _takeoff = State(initialValue: startingTakeoff)
        _landing = State(initialValue: nearest(suggested ? recorded.suggestedLandingMs : recorded.contactMs))
        _index = State(initialValue: startingTakeoff.flatMap { times.firstIndex(of: $0) } ?? 0)
    }

    private var timestampMs: Int64 { times[index] }
    private var validEdges: Bool {
        guard let takeoff, let landing else { return false }
        return landing > takeoff && landing - takeoff <= 1_000
    }

    var body: some View {
        let current = index
        Form {
            Section {
                jumpText("jumpCapture.frameInstructions")
                if usesSuggestion {
                    jumpText("jumpCapture.suggestedFrames").foregroundStyle(.secondary)
                }
                if let frame, frame.index == index {
                    Image(frame.image, scale: 1, label: jumpText("jumpCapture.previewFrame"))
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: .infinity, maxHeight: 250)
                        .privacySensitive()
                } else if failedFrame == index {
                    jumpText("jumpCapture.frameUnavailable").foregroundStyle(.secondary)
                } else {
                    ProgressView { jumpText("jumpCapture.loadingFrame") }
                }
                Stepper(value: $index, in: 0...(times.count - 1)) {
                    jumpText("jumpCapture.frameIndex \(index + 1) \(times.count)")
                }
                Slider(value: Binding(get: { Double(index) }, set: { index = Int($0) }),
                       in: 0...Double(times.count - 1), step: 1) {
                    jumpText("jumpCapture.framePosition")
                }
                .accessibilityValue(jumpText("jumpCapture.frameIndex \(index + 1) \(times.count)"))
                timestamp(timestampMs, times: times, locale: locale)
            }.disabled(applying != nil)
            Section {
                edgeRow("jumpCapture.takeoff", takeoff)
                Button {
                    takeoff = timestampMs
                    applyFailed = false
                } label: { jumpText("jumpCapture.markTakeoff") }
                    .disabled(frame?.index != index)
                edgeRow("jumpCapture.landing", landing)
                Button {
                    landing = timestampMs
                    applyFailed = false
                } label: { jumpText("jumpCapture.markLanding") }
                    .disabled(frame?.index != index)
            } footer: {
                if !validEdges { jumpText("jumpCapture.edgeOrder") }
            }
            .disabled(applying != nil)
            Section {
                if applying != nil {
                    ProgressView { jumpText("jumpCapture.applying") }
                } else {
                    Button(action: apply) { jumpText("jumpCapture.apply") }.disabled(!validEdges)
                }
                if applyFailed {
                    jumpText("jumpCapture.manualFailed").foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle(jumpText("jumpCapture.frames"))
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button { dismiss() } label: { jumpText("jumpCapture.cancel") }
            }
        }
        .task(id: current) { await loadFrame(current) }
        .onDisappear { applying?.cancel() }
    }

    private func edgeRow(_ title: LocalizedStringKey, _ edge: Int64?) -> some View {
        LabeledContent {
            if let edge {
                timestamp(edge, times: times, locale: locale)
            } else {
                jumpText("jumpCapture.unmarked").foregroundStyle(.secondary)
            }
        } label: { jumpText(title) }
    }

    private func loadFrame(_ index: Int) async {
        guard recorded.sampleTimes.indices.contains(index), !Task.isCancelled else { return }
        let asset = AVURLAsset(url: clip.url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        generator.maximumSize = CGSize(width: 720, height: 720)
        let requested = recorded.sampleTimes[index]
        do {
            let generated = try await generator.image(at: requested)
            guard !Task.isCancelled, self.index == index else { return }
            if CMTimeCompare(generated.actualTime, requested) == 0 {
                frame = Frame(index: index, image: generated.image)
                failedFrame = nil
            } else {
                failedFrame = index
            }
        } catch {
            guard !Task.isCancelled, self.index == index else { return }
            failedFrame = index
        }
    }

    private func apply() {
        guard applying == nil, validEdges, let takeoff, let landing else { return }
        applyFailed = false
        applying = Task {
            defer { applying = nil }
            do {
                let result = try await RecordedJumpAnalyzer.review(recorded, takeoffMs: takeoff, landingMs: landing)
                try Task.checkCancellation()
                guard result.metrics.hasFlight else { applyFailed = true; return }
                onApply(result)
                dismiss()
            } catch {
                guard !Task.isCancelled else { return }
                applyFailed = true
            }
        }
    }
}

private func jumpText(_ key: LocalizedStringKey) -> Text {
    Text(key, tableName: "JumpCapture")
}

private func jumpTechniqueText(_ key: LocalizedStringKey) -> Text {
    Text(key, tableName: "Technique")
}

private func timestamp(_ pts: Int64, times: [Int64], locale: Locale) -> Text {
    let elapsed = pts - (times.first ?? 0)
    return jumpTechniqueText("technique.units.ms \(elapsed.formatted(.number.locale(locale)))").monospacedDigit()
}

private func warningTitle(_ warning: String) -> LocalizedStringKey {
    switch warning {
    case "no_flight_detected": "technique.warning.noFlight"
    case "low_fps": "technique.warning.lowRate"
    case "low_visibility": "technique.warning.visibility"
    case "uncertain_timing": "technique.warning.uncertain"
    case "single_leg_view": "technique.warning.singleLeg"
    case "manual_edges": "technique.warning.manual"
    default: "technique.warning.unknown"
    }
}
