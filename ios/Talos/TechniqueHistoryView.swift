import SwiftUI
import TalosCore

struct TechniqueHistoryView: View {
    private struct Request: Equatable {
        let sessionID: UUID
        let kind: TechniqueHistoryEntry.Kind
        let offset: Int
        let revision: Int
    }

    private let limit = 20
    let requestSignIn: () -> Void
    private let showsTools: Bool
    @Environment(ClubAccount.self) private var account
    @State private var kind: TechniqueHistoryEntry.Kind
    @State private var offset = 0
    @State private var revision = 0
    @State private var loaded: Request?
    @State private var failure: Request?
    @State private var entries: [TechniqueHistoryEntry] = []
    @State private var catalogue: [String: FormHistoryExercise] = [:]
    @State private var hasOlder = false

    init(kind: TechniqueHistoryEntry.Kind = .jumps, showsTools: Bool = false, requestSignIn: @escaping () -> Void) {
        _kind = State(initialValue: kind)
        self.showsTools = showsTools
        self.requestSignIn = requestSignIn
    }

    private var request: Request {
        Request(sessionID: account.sessionID, kind: kind, offset: offset, revision: revision)
    }

    var body: some View {
        let current = request
        Group {
            if account.session?.user.role == "athlete" {
                List {
                    if showsTools {
                        Section {
                            NavigationLink { RecordedJumpView() } label: { techniqueText("technique.jump") }
                            NavigationLink { RecordedFormCatalogueView() } label: { techniqueText("technique.form") }
                            NavigationLink { OutdoorCardioView() } label: { outdoorCardioText("cardio.title") }
                            FieldTestLinks()
                        }
                    }
                    Picker(selection: $kind) {
                        techniqueText("technique.jumps").tag(TechniqueHistoryEntry.Kind.jumps)
                        techniqueText("technique.form").tag(TechniqueHistoryEntry.Kind.form)
                    } label: {
                        techniqueText("technique.history")
                    }
                    .pickerStyle(.segmented)

                    if loaded?.sessionID == current.sessionID, loaded?.kind == current.kind {
                        if entries.isEmpty {
                            techniqueText(kind == .jumps ? "technique.emptyJumps" : "technique.emptyForm")
                                .foregroundStyle(.secondary)
                        }
                        ForEach(entries, content: entryRow)
                    }

                    if failure == current {
                        techniqueText("technique.failed").foregroundStyle(.secondary)
                        Button { revision += 1 } label: { techniqueText("technique.retry") }
                    } else if loaded != current {
                        ProgressView { techniqueText("technique.loading") }
                    } else if hasOlder {
                        Button { offset += limit } label: { techniqueText("technique.older") }
                    }
                }
                .toolbar {
                    ToolbarItem(placement: .primaryAction) {
                        Button {
                            offset = 0
                            revision += 1
                        } label: {
                            Image(systemName: "arrow.clockwise")
                        }
                        .accessibilityLabel(techniqueText("technique.refresh"))
                    }
                }
                .onChange(of: kind) { _, _ in
                    offset = 0
                }
                .task(id: current) { await load(current) }
            } else {
                ContentUnavailableView {
                    Label { techniqueText("technique.history") } icon: { Image(systemName: "viewfinder") }
                } description: {
                    techniqueText("technique.athleteRequired")
                } actions: {
                    if account.session == nil {
                        Button(action: requestSignIn) { techniqueText("technique.signIn") }
                    }
                }
            }
        }
        .navigationTitle(techniqueText("technique.title"))
    }

    private func entryRow(_ entry: TechniqueHistoryEntry) -> some View {
        NavigationLink {
            TechniqueEntryDetail(entry: entry, catalogue: catalogue)
        } label: {
            TechniqueEntrySummary(entry: entry, catalogue: catalogue)
        }
    }

    private func load(_ selected: Request) async {
        guard request == selected, let session = account.session, session.user.role == "athlete" else { return }
        let api = ClubAPI(server: session.server)
        do {
            let page = try await api.techniqueHistory(selected.kind, session: session, offset: selected.offset, limit: limit)
            let formCatalogue = selected.kind == .form && selected.offset == 0
                ? try? await api.techniqueCatalogue(session: session) : nil
            guard !Task.isCancelled, request == selected else { return }
            if selected.offset == 0 { entries.removeAll() }
            if let formCatalogue {
                catalogue = Dictionary(formCatalogue.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            }
            var known = Set(entries.map(\.id))
            entries += page.filter { known.insert($0.id).inserted }
            hasOlder = page.count == limit
            loaded = selected
            failure = nil
        } catch {
            guard !Task.isCancelled, request == selected else { return }
            if error as? ClubError == .http(401) { try? account.expire(selected.sessionID) }
            failure = selected
        }
    }
}

private struct TechniqueEntrySummary: View {
    let entry: TechniqueHistoryEntry
    let catalogue: [String: FormHistoryExercise]
    @Environment(\.locale) private var locale

    private var language: String { locale.language.languageCode?.identifier ?? "en" }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            switch entry {
            case .jump(let jump):
                techniqueText(jumpTitle(jump.test)).font(.headline)
                if let height = jump.estimatedHeight {
                    labeledReading("technique.height", height, "cm")
                }
                if !jump.hasFlight {
                    techniqueText("technique.warning.noFlight").foregroundStyle(.secondary)
                } else if jump.warnings.contains("uncertain_timing") || jump.warnings.contains("low_fps") {
                    techniqueText("technique.timingCaution").foregroundStyle(.secondary)
                }
                jumpDate(jump)
            case .form(let set):
                let exercise = catalogue[set.exercise]
                HStack {
                    if let exercise {
                        Text(verbatim: exercise.name(language: language)).font(.headline)
                    } else {
                        formFallbackTitle(set.exercise).font(.headline)
                    }
                    if let side = set.side, side == "L" || side == "R" {
                        techniqueText(side == "L" ? "technique.left" : "technique.right")
                            .foregroundStyle(.secondary)
                    }
                }
                if set.isHold, let hold = set.summary.holdMs {
                    labeledReading("technique.hold", Double(hold) / 1000, "s")
                } else if !set.isHold {
                    techniqueText("technique.completeCount \(set.summary.repetitionCount)").monospacedDigit()
                    if set.summary.partialCount > 0 || set.summary.unclearCount > 0 {
                        techniqueText("technique.otherCounts \(set.summary.partialCount) \(set.summary.unclearCount)")
                            .foregroundStyle(.secondary)
                    }
                }
                techniqueDate(set.createdAt, locale: locale).font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func labeledReading(_ label: LocalizedStringKey, _ value: Double, _ unit: String) -> some View {
        LabeledContent {
            techniqueMeasurement(value, unit: unit, locale: locale).monospacedDigit()
        } label: {
            techniqueText(label)
        }
    }

    @ViewBuilder
    private func jumpDate(_ jump: JumpHistoryEntry) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            let receipt = dateLabel(jump.createdAt, locale: locale)
            if jump.observationSource == "camera", let day = jump.observedLocalDay {
                techniqueText("technique.captured \(localDayLabel(day, locale: locale))")
                techniqueText("technique.synced \(receipt)")
            } else if jump.observationSource == "unknown" {
                techniqueText("technique.captureUnknown")
                techniqueText("technique.synced \(receipt)")
            } else {
                techniqueText("technique.saved \(receipt)")
            }
        }
        .font(.subheadline)
        .foregroundStyle(.secondary)
    }
}

private struct TechniqueEntryDetail: View {
    let entry: TechniqueHistoryEntry
    let catalogue: [String: FormHistoryExercise]
    @Environment(\.locale) private var locale

    private var language: String { locale.language.languageCode?.identifier ?? "en" }

    var body: some View {
        List {
            Section {
                TechniqueEntrySummary(entry: entry, catalogue: catalogue)
            }
            switch entry {
            case .jump(let jump): jumpDetail(jump)
            case .form(let set): formDetail(set)
            }
        }
        .navigationTitle(techniqueText("technique.result"))
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder
    private func jumpDetail(_ jump: JumpHistoryEntry) -> some View {
        if jump.hasFlight {
            Section {
                measurement("technique.flight", jump.flightTimeMs, "ms")
                measurement("technique.rate", jump.fps, "fps")
                measurement("technique.contactLeft", jump.kneeFlexionContactL, "°")
                measurement("technique.contactRight", jump.kneeFlexionContactR, "°")
                measurement("technique.peakLeft", jump.kneeFlexionPeakL, "°")
                measurement("technique.peakRight", jump.kneeFlexionPeakR, "°")
                measurement("technique.fppaLeft", jump.fppaPeakL, "°")
                measurement("technique.fppaRight", jump.fppaPeakR, "°")
                measurement("technique.kneeAnkle", jump.kneeAnkleRatio, "×")
                measurement("technique.asymmetry", jump.flexionAsymmetryPct, "%")
            } header: {
                techniqueText("technique.measurements")
            }
        }
        warnings(jump.warnings.filter { $0 != "no_flight_detected" })
    }

    @ViewBuilder
    private func formDetail(_ set: FormHistoryEntry) -> some View {
        Section {
            switch set.view {
            case "front": techniqueText("technique.front")
            case "side": techniqueText("technique.side")
            default: EmptyView()
            }
            switch set.source {
            case "live": techniqueText("technique.live")
            case "video": techniqueText("technique.video")
            default: EmptyView()
            }
            if set.isHold {
                measurement("technique.inBand", set.summary.inBandMs.map { Double($0) / 1000 }, "s")
            }
        } header: {
            techniqueText("technique.measurements")
        }
        warnings(set.warnings)
        ForEach(set.repetitions) { repetition in
            Section {
                techniqueText(repStatus(repetition.status)).font(.headline)
                ForEach(Array(repetition.reasons.enumerated()), id: \.offset) { _, reason in
                    techniqueText(repReason(reason)).foregroundStyle(.secondary)
                }
                if repetition.status == "complete" || repetition.status == "partial" {
                    if let checks = repetition.checks {
                        ForEach(checks.keys.sorted(), id: \.self) { key in
                            let descriptor = catalogue[set.exercise]?.checks.first { $0.key == key }
                            let title = descriptor.map { Text(verbatim: $0.label(language: language)) }
                                ?? Text(verbatim: key.replacingOccurrences(of: "_", with: " ").capitalized)
                            measurement(title, checks[key] ?? nil, descriptor?.unit ?? "")
                        }
                    } else {
                        measurement("technique.depth", repetition.depth, "°")
                        measurement("technique.peakLeft", repetition.kneeFlexionPeakL, "°")
                        measurement("technique.peakRight", repetition.kneeFlexionPeakR, "°")
                        measurement("technique.fppaLeft", repetition.fppaL, "°")
                        measurement("technique.fppaRight", repetition.fppaR, "°")
                        measurement("technique.asymmetry", repetition.flexionAsymmetryPct, "%")
                    }
                    measurement("technique.descent", repetition.descentTimeMs, "ms")
                    measurement("technique.ascent", repetition.ascentTimeMs, "ms")
                }
            } header: {
                techniqueText("technique.rep \(repetition.index)")
            }
        }
    }

    private func warnings(_ warnings: [String]) -> some View {
        ForEach(Array(warnings.enumerated()), id: \.offset) { _, warning in
            Label {
                techniqueText(warningLabel(warning))
            } icon: {
                Image(systemName: "exclamationmark.triangle")
            }
        }
    }

    private func measurement(_ label: LocalizedStringKey, _ value: Double?, _ unit: String) -> some View {
        measurement(techniqueText(label), value, unit)
    }

    @ViewBuilder
    private func measurement(_ label: Text, _ value: Double?, _ unit: String) -> some View {
        if let value {
            LabeledContent {
                techniqueMeasurement(value, unit: unit, locale: locale).monospacedDigit()
            } label: {
                label
            }
        }
    }
}

func techniqueText(_ key: LocalizedStringKey) -> Text {
    Text(key, tableName: "Technique")
}

func techniqueMeasurement(_ value: Double, unit: String, locale: Locale) -> Text {
    let number = value.formatted(.number.precision(.fractionLength(0...2)).locale(locale))
    return switch unit {
    case "cm": techniqueText("technique.units.cm \(number)")
    case "ms": techniqueText("technique.units.ms \(number)")
    case "s": techniqueText("technique.units.s \(number)")
    case "fps": techniqueText("technique.units.fps \(number)")
    case "× torso": techniqueText("technique.units.torso \(number)")
    case "%", "°": Text(verbatim: number + unit)
    case "": Text(verbatim: number)
    default: Text(verbatim: number + " " + unit)
    }
}

private func jumpTitle(_ test: String) -> LocalizedStringKey {
    switch test {
    case "cmj": "technique.cmj"
    case "drop_jump": "technique.dropJump"
    case "readiness": "technique.readiness"
    default: "technique.jump"
    }
}

private func formFallbackTitle(_ exercise: String) -> Text {
    switch exercise {
    case "squat": techniqueText("technique.squat")
    case "single_leg_squat": techniqueText("technique.singleLegSquat")
    default: Text(verbatim: exercise.replacingOccurrences(of: "_", with: " ").capitalized)
    }
}

private func techniqueDate(_ timestamp: String, locale: Locale) -> Text {
    Text(verbatim: dateLabel(timestamp, locale: locale))
}

private func dateLabel(_ timestamp: String, locale: Locale) -> String {
    let date = (try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(timestamp))
        ?? (try? Date.ISO8601FormatStyle().parse(timestamp))
    return date?.formatted(.dateTime.year().month(.abbreviated).day().hour().minute().locale(locale)) ?? timestamp
}

private func localDayLabel(_ day: String, locale: Locale) -> String {
    let dated = Calendar(identifier: .gregorian)
    let iso = Date.ISO8601FormatStyle(timeZone: .gmt).year().month().day().dateSeparator(.dash)
    let localized = Date.FormatStyle(date: .abbreviated, time: .omitted, locale: locale, calendar: dated, timeZone: .gmt)
    return (try? iso.parse(day))?.formatted(localized) ?? day
}

func warningLabel(_ warning: String) -> LocalizedStringKey {
    switch warning {
    case "low_fps": "technique.warning.lowRate"
    case "low_visibility": "technique.warning.visibility"
    case "uncertain_timing": "technique.warning.uncertain"
    case "single_leg_view": "technique.warning.singleLeg"
    case "manual_edges": "technique.warning.manual"
    case "unclear_reps": "technique.warning.unclearReps"
    default: "technique.warning.unknown"
    }
}

func repStatus(_ status: String) -> LocalizedStringKey {
    switch status {
    case "complete": "technique.complete"
    case "partial": "technique.partial"
    default: "technique.unclear"
    }
}

func repReason(_ reason: String) -> LocalizedStringKey {
    switch reason {
    case "below_min_depth": "technique.reason.depth"
    case "incomplete_start": "technique.reason.start"
    case "incomplete_end": "technique.reason.end"
    case "tracking_gap": "technique.reason.gap"
    case "too_fast": "technique.reason.speed"
    case "degenerate_geometry": "technique.reason.geometry"
    default: "technique.warning.unknown"
    }
}
