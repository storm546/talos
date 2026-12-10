import AVFoundation
import Observation
import SwiftUI
import TalosCore
import UIKit
import UserNotifications

@MainActor
struct IntervalTimerView: View {
    private struct Preset: Codable, Identifiable {
        var id = UUID()
        let mode: IntervalPlan.Mode
        let work: Int
        let rest: Int
        let rounds: Int
        let minutes: Int
    }

    private struct CheckInOffer: Hashable {
        let day: String
        let minutes: Int
    }

    @Environment(\.locale) private var locale
    @Environment(ClubAccount.self) private var account
    @AppStorage("timer.mode") private var mode = IntervalPlan.Mode.intervals
    @AppStorage("timer.work") private var work = 40
    @AppStorage("timer.rest") private var rest = 20
    @AppStorage("timer.rounds") private var rounds = 8
    @AppStorage("timer.emom") private var emomMinutes = 10
    @AppStorage("timer.amrap") private var amrapMinutes = 12
    @AppStorage("timer.restLength") private var restLength = 90
    @AppStorage("timer.voice") private var voiceCues = true
    @AppStorage("timer.presets") private var presetData = Data()
    @FocusState private var focusedInput: String?
    @State private var timer = RunningIntervals.shared
    @State private var checkInOffer: CheckInOffer?

    private var minutes: Int { mode == .amrap ? amrapMinutes : emomMinutes }
    private var restSeconds: Int { mode == .rest ? restLength : rest }
    private var plan: IntervalPlan {
        IntervalPlan(mode: mode, work: work, rest: restSeconds, rounds: rounds, minutes: minutes)
    }

    private var inputsAreValid: Bool {
        switch mode {
        case .intervals:
            (1...3_600).contains(work) && (0...3_600).contains(rest) && (1...99).contains(rounds)
        case .emom, .amrap:
            (1...120).contains(minutes)
        case .rest:
            (1...3_600).contains(restLength)
        case .stopwatch, .tabata:
            true
        }
    }

    private var presets: [Preset] {
        (try? JSONDecoder().decode([Preset].self, from: presetData)) ?? []
    }

    var body: some View {
        Form {
            if let run = timer.run {
                if run.status == .finished {
                    results(run)
                } else {
                    running(run)
                }
            } else {
                setup
            }
        }
        .navigationTitle(Text("timers.title", tableName: "Timers"))
        .navigationDestination(item: $checkInOffer) { offer in
            CheckInView(day: offer.day, additionalTrainingMinutes: offer.minutes) { timer.reset() }
        }
        .toolbar {
            if focusedInput != nil {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button { focusedInput = nil } label: { title("timers.keyboardDone") }
                }
            }
        }
    }

    @ViewBuilder private var setup: some View {
        Section {
            Picker(selection: $mode) {
                ForEach(IntervalPlan.Mode.allCases, id: \.self) { item in
                    modeTitle(item).tag(item)
                }
            } label: { title("timers.mode") }
        }
        Section {
            readout(seconds: plan.seconds, phase: modeTitle(mode), phases: plan.phases)
                .listRowInsets(EdgeInsets())
        }
        Section {
            switch mode {
            case .intervals:
                number("timers.workSeconds", value: $work, range: 1...3_600)
                number("timers.restSeconds", value: $rest, range: 0...3_600)
                number("timers.rounds", value: $rounds, range: 1...99)
            case .emom:
                number("timers.minutes", value: $emomMinutes, range: 1...120)
            case .amrap:
                number("timers.minutes", value: $amrapMinutes, range: 1...120)
            case .rest:
                number("timers.restSeconds", value: $restLength, range: 1...3_600)
            case .tabata, .stopwatch:
                EmptyView()
            }
            Toggle(isOn: $voiceCues) { title("timers.voice") }
            Button {
                focusedInput = nil
                timer.start(plan, voice: voiceCues, locale: locale)
            } label: {
                title("timers.start").frame(minHeight: 44)
            }
            .disabled(!inputsAreValid)
            .accessibilityIdentifier("interval-timer-start")
        } footer: {
            title(LocalizedStringKey("timers.tip." + mode.rawValue))
        }
        Section {
            ForEach(presets) { preset in
                Button { choose(preset) } label: { presetLabel(preset) }
            }
            .onDelete { offsets in
                var next = presets
                next.remove(atOffsets: offsets)
                setPresets(next)
            }
            Button {
                setPresets(presets + [Preset(mode: mode, work: work, rest: restSeconds, rounds: rounds, minutes: minutes)])
            } label: { title("timers.savePreset") }
                .disabled(!inputsAreValid)
        } header: {
            title("timers.presets")
        }
    }

    @ViewBuilder private func running(_ run: IntervalRun) -> some View {
        let remaining = run.remaining(at: timer.now)
        let elapsed = run.elapsed(at: timer.now)
        let current = run.phase
        Section {
            readout(seconds: current == nil ? wholeSeconds(elapsed) : wholeSeconds(remaining, roundedUp: true),
                    phase: current.map(phaseTitle) ?? modeTitle(.stopwatch),
                    phases: run.plan.phases,
                    marker: current.map { phasePosition(run, phase: $0, remaining: remaining) })
                .listRowInsets(EdgeInsets())
            if let current, run.plan.mode != .rest {
                Text("timers.round \(current.round) \(current.rounds)", tableName: "Timers")
            }
            if current != nil {
                LabeledContent { Text(clock(wholeSeconds(elapsed))).monospacedDigit() } label: { title("timers.elapsed") }
            }
        }
        Section {
            Button {
                timer.togglePause()
            } label: {
                title(run.status == .paused ? "timers.resume" : "timers.pause").frame(minHeight: 44)
            }
            if run.plan.mode == .rest {
                Button { timer.adjustRest(by: -15) } label: { title("timers.minusRest").frame(minHeight: 44) }
                Button { timer.adjustRest(by: 15) } label: { title("timers.plusRest").frame(minHeight: 44) }
            } else if current != nil {
                Button { timer.skip() } label: { title("timers.skip").frame(minHeight: 44) }
                    .disabled(run.status == .paused)
            }
            Button(role: .destructive) {
                timer.stop()
            } label: { title("timers.stop").frame(minHeight: 44) }
        } footer: {
            if current != nil { title("timers.background") }
        }
    }

    @ViewBuilder private func results(_ run: IntervalRun) -> some View {
        let elapsed = wholeSeconds(run.elapsed(at: timer.now))
        Section {
            readout(seconds: elapsed, phase: title("timers.finished"))
                .listRowInsets(EdgeInsets())
            if run.plan.mode != .rest && run.plan.mode != .stopwatch {
                LabeledContent {
                    Text(run.completedWork, format: .number).monospacedDigit()
                } label: { title("timers.completed") }
            }
        }
        if account.session?.user.role == "athlete", let minutes = run.checkInMinutes(at: timer.now) {
            Section {
                Button {
                    checkInOffer = CheckInOffer(day: talosDay(), minutes: minutes)
                } label: {
                    Text("timers.log \(minutes)", tableName: "Timers").frame(minHeight: 44)
                }
                .accessibilityIdentifier("interval-timer-log")
            } footer: {
                title("timers.logNote")
            }
        }
        Section {
            Button { timer.reset() } label: { title("timers.again").frame(minHeight: 44) }
        }
    }

    private func number(_ key: String, value: Binding<Int>, range: ClosedRange<Int>) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            let label = LocalizedStringKey(key)
            title(label)
            TextField(value: value, format: .number.grouping(.never)) { title(label) }
                .keyboardType(.numberPad)
                .monospacedDigit()
                .frame(minHeight: 44)
                .focused($focusedInput, equals: key)
            if !range.contains(value.wrappedValue) {
                Text("timers.range \(range.lowerBound) \(range.upperBound)", tableName: "Timers")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func readout(seconds: Int, phase: Text, phases: [IntervalPlan.Phase] = [],
                         marker: Double? = nil) -> some View {
        VStack(spacing: 8) {
            phase
                .font(.headline)
                .foregroundStyle(Color(red: 1, green: 0.83, blue: 0))
            Text(clock(seconds))
                .font(.system(.largeTitle, design: .monospaced, weight: .bold))
                .foregroundStyle(.white)
                .minimumScaleFactor(0.7)
                .accessibilityLabel(timerDuration(seconds))
            if !phases.isEmpty {
                phaseStrip(phases, marker: marker)
                    .padding(.top, 5)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(20)
        .background(Color(red: 0.07, green: 0.08, blue: 0.09))
        .accessibilityElement(children: .combine)
    }

    private func timerDuration(_ seconds: Int) -> Text {
        let formatter = DateComponentsFormatter()
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = locale
        formatter.calendar = calendar
        formatter.allowedUnits = [.hour, .minute, .second]
        formatter.unitsStyle = .spellOut
        return Text(verbatim: formatter.string(from: TimeInterval(seconds)) ?? clock(seconds))
    }

    private func clock(_ seconds: Int) -> String {
        if seconds >= 3_600 {
            return String(format: "%lld:%02lld:%02lld", Int64(seconds / 3_600), Int64(seconds / 60 % 60), Int64(seconds % 60))
        }
        return String(format: "%lld:%02lld", Int64(seconds / 60), Int64(seconds % 60))
    }

    private func phaseStrip(_ phases: [IntervalPlan.Phase], marker: Double?) -> some View {
        Canvas { context, size in
            let rate = size.width / CGFloat(phases.reduce(0) { $0 + $1.seconds })
            var x: CGFloat = 0
            for phase in phases {
                let width = rate * CGFloat(phase.seconds)
                let paint: Color = phase.kind == .work ? Color(red: 1, green: 0.83, blue: 0) : .white.opacity(0.28)
                let bar = CGRect(x: x, y: 1, width: max(0, width - min(1, width / 4)), height: size.height - 2)
                context.fill(Path(bar), with: .color(paint))
                x += width
            }
            if let marker {
                let x = min(max(0, size.width * CGFloat(marker) - 1), max(0, size.width - 2))
                context.fill(Path(CGRect(x: x, y: 0, width: 2, height: size.height)), with: .color(.white))
            }
        }
        .frame(height: 10)
        .accessibilityHidden(true)
    }

    private func phasePosition(_ run: IntervalRun, phase: IntervalPlan.Phase, remaining: Duration) -> Double {
        let preceding = Double(run.plan.phases.prefix(run.index).reduce(0) { $0 + $1.seconds })
        let timeLeft = Double(remaining.components.seconds) + Double(remaining.components.attoseconds) / 1e18
        let phaseElapsed = max(0, Double(phase.seconds) - timeLeft)
        return (preceding + phaseElapsed) / Double(run.plan.seconds)
    }

    private func choose(_ preset: Preset) {
        mode = preset.mode
        switch preset.mode {
        case .intervals:
            work = preset.work
            rest = preset.rest
            rounds = preset.rounds
        case .emom:
            emomMinutes = preset.minutes
        case .amrap:
            amrapMinutes = preset.minutes
        case .rest:
            restLength = preset.rest
        case .tabata, .stopwatch:
            break
        }
    }

    private func setPresets(_ next: [Preset]) {
        if let data = try? JSONEncoder().encode(next) { presetData = data }
    }

    private func presetLabel(_ preset: Preset) -> some View {
        let presetPlan = IntervalPlan(mode: preset.mode, work: preset.work, rest: preset.rest,
                                      rounds: preset.rounds, minutes: preset.minutes)
        return LabeledContent {
            if preset.mode != .stopwatch { Text(clock(presetPlan.seconds)).monospacedDigit() }
        } label: {
            if preset.mode == .intervals {
                Text("timers.presetIntervals \(preset.work) \(preset.rest) \(preset.rounds)", tableName: "Timers")
            } else {
                modeTitle(preset.mode)
            }
        }
    }

    private func title(_ key: LocalizedStringKey) -> Text { Text(key, tableName: "Timers") }

    private func modeTitle(_ item: IntervalPlan.Mode) -> Text {
        title(LocalizedStringKey("timers.mode." + item.rawValue))
    }

    private func phaseTitle(_ phase: IntervalPlan.Phase) -> Text {
        title(LocalizedStringKey(phaseKey(phase.kind)))
    }
}

private func phaseKey(_ kind: IntervalPlan.Phase.Kind) -> String {
    switch kind {
    case .ready: "timers.ready"
    case .work: "timers.work"
    case .rest: "timers.rest"
    }
}

private func wholeSeconds(_ duration: Duration, roundedUp: Bool = false) -> Int {
    let parts = duration.components
    return Int(parts.seconds) + (roundedUp && parts.attoseconds > 0 ? 1 : 0)
}

/// Keeps one timer for the app. A navigation change leaves it running.
@MainActor
@Observable
final class RunningIntervals {
    static let shared = RunningIntervals()
    private static let alertPrefix = "talos.timer."

    private(set) var run: IntervalRun?
    private(set) var now = ContinuousClock().now

    @ObservationIgnored private var ticker: Task<Void, Never>?
    @ObservationIgnored private let speech = AVSpeechSynthesizer()
    @ObservationIgnored private var alertIDs: [String] = []
    @ObservationIgnored private var schedule = UUID()
    @ObservationIgnored private var lastSecond: Int?
    @ObservationIgnored private var voice = true
    @ObservationIgnored private var locale: Locale = .current

    func start(_ plan: IntervalPlan, voice: Bool, locale: Locale) {
        self.voice = voice
        self.locale = locale
        now = ContinuousClock().now
        run = IntervalRun(plan: plan, now: now)
        lastSecond = nil
        if let phase = run?.phase, plan.mode != .rest { speak(cueText(phase)) }
        reschedule()
        tick()
    }

    func togglePause() {
        let previous = run?.status
        update { $0.togglePause(at: $1) }
        speech.stopSpeaking(at: .immediate)
        lastSecond = nil
        if run?.status == .running {
            tick()
        } else {
            ticker?.cancel()
            if previous == .running, run?.status == .finished { transition() }
        }
        reschedule()
    }

    func skip() {
        let previous = run?.index
        update { $0.skip(at: $1) }
        if previous != run?.index { transition() }
        reschedule()
    }

    func adjustRest(by seconds: Int) {
        let previous = run?.status
        update { $0.adjustRest(by: seconds, at: $1) }
        if previous == .running, run?.status == .finished {
            ticker?.cancel()
            speech.stopSpeaking(at: .immediate)
            transition()
        }
        reschedule()
    }

    func stop() {
        update { $0.stop(at: $1) }
        ticker?.cancel()
        speech.stopSpeaking(at: .immediate)
        reschedule()
    }

    func reset() {
        ticker?.cancel()
        speech.stopSpeaking(at: .immediate)
        run = nil
        reschedule()
    }

    private func update(_ body: (inout IntervalRun, ContinuousClock.Instant) -> Void) {
        now = ContinuousClock().now
        if var current = run {
            body(&current, now)
            run = current
        }
    }

    private func tick() {
        ticker?.cancel()
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                guard let self, self.advance() else { return }
                try? await Task.sleep(for: .milliseconds(200))
            }
        }
    }

    private func advance() -> Bool {
        guard let before = run, before.status == .running else { return false }
        update { $0.update(at: $1) }
        guard let run else { return false }
        if run.index != before.index {
            transition()
        } else if let phase = run.phase {
            let second = wholeSeconds(run.remaining(at: now), roundedUp: true)
            if second != lastSecond {
                lastSecond = second
                if phase.seconds >= 20 && second == 10 {
                    speak(localized("timers.ten"))
                } else if (1...3).contains(second), UIApplication.shared.applicationState == .active {
                    UISelectionFeedbackGenerator().selectionChanged()
                }
            }
        }
        return run.status == .running
    }

    private func transition() {
        lastSecond = nil
        guard UIApplication.shared.applicationState == .active, let run else { return }
        if run.status == .finished {
            speak(localized(run.plan.mode == .rest ? "timers.restFinished" : "timers.finished"))
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        } else if let phase = run.phase {
            speak(cueText(phase))
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        }
    }

    private func speak(_ words: String) {
        guard voice, UIApplication.shared.applicationState == .active else { return }
        speech.stopSpeaking(at: .immediate)
        let utterance = AVSpeechUtterance(string: words)
        utterance.voice = AVSpeechSynthesisVoice(language: locale.language.languageCode?.identifier == "bg" ? "bg-BG" : "en-US")
        speech.speak(utterance)
    }

    private func cueText(_ phase: IntervalPlan.Phase) -> String {
        if phase.kind == .work {
            return String(format: localized("timers.round %lld %lld"), locale: locale,
                          Int64(phase.round), Int64(phase.rounds))
        }
        return localized(phaseKey(phase.kind))
    }

    private func localized(_ key: String) -> String {
        let language = locale.language.languageCode?.identifier == "bg" ? "bg" : "en"
        let bundle = Bundle.main.path(forResource: language, ofType: "lproj").flatMap(Bundle.init(path:)) ?? .main
        return bundle.localizedString(forKey: key, value: nil, table: "Timers")
    }

    func removeOrphanedAlerts() async {
        guard run == nil else { return }
        let previous = schedule
        let center = UNUserNotificationCenter.current()
        let stale = await center.pendingNotificationRequests().map(\.identifier)
            .filter { $0.hasPrefix(Self.alertPrefix) }
        guard !Task.isCancelled, run == nil, schedule == previous else { return }
        center.removePendingNotificationRequests(withIdentifiers: stale)
    }

    private func reschedule() {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: alertIDs)
        center.removeDeliveredNotifications(withIdentifiers: alertIDs)
        alertIDs = []
        schedule = UUID()
        let current = schedule
        guard run?.status == .running, run?.phase != nil else { return }

        Task {
            guard (try? await center.requestAuthorization(options: [.alert, .sound])) == true,
                  schedule == current, let run else { return }
            let stale = await center.pendingNotificationRequests()
                .map(\.identifier).filter { $0.hasPrefix(Self.alertPrefix) }
            guard schedule == current else { return }
            center.removePendingNotificationRequests(withIdentifiers: stale)
            let requestedAt = ContinuousClock().now
            let cues = run.upcomingCues(at: requestedAt)
            // Bound queued alerts so an interval session leaves room for other app notifications.
            let scheduled = Array(cues.dropLast().prefix(12)) + Array(cues.suffix(1))
            for cue in scheduled {
                guard schedule == current else { return }
                let content = UNMutableNotificationContent()
                content.title = localized("timers.title")
                content.body = cue.phase.map(cueText) ??
                    localized(run.plan.mode == .rest ? "timers.restFinished" : "timers.finished")
                content.sound = .default
                let remaining = ContinuousClock().now.duration(to: requestedAt + cue.delay)
                guard remaining > .zero else { continue }
                let seconds = Double(remaining.components.seconds) + Double(remaining.components.attoseconds) / 1e18
                let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, seconds), repeats: false)
                let id = Self.alertPrefix + UUID().uuidString
                alertIDs.append(id)
                try? await center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
                if schedule != current { center.removePendingNotificationRequests(withIdentifiers: [id]) }
            }
        }
    }
}
