import AVFoundation
import AudioToolbox
import Combine
import SwiftUI
import TalosCore
import UIKit

/// Guided yoga sessions that follow the person's setup answers, matching Android's YogaScreen.
struct YogaPracticeView: View {
    @Environment(ClubAccount.self) private var account
    @Environment(\.locale) private var locale
    @SceneStorage("training.yoga.position") private var position: String?
    @AccessibilityFocusState private var headingFocused: Bool
    @State private var practice: YogaPractice?
    @State private var record = YogaStore.Record()
    @State private var conditions: Set<String> = []
    @State private var restored = false
    @State private var spoken = -1
    @State private var lastTick: Date?
    @State private var doneMinutes: Int?
    @State private var paceNote: String?
    @State private var speech = AVSpeechSynthesizer()
    private let clock = Timer.publish(every: 0.25, on: .main, in: .common).autoconnect()

    private var owner: String? { account.session?.owner }

    var body: some View {
        ScrollViewReader { reader in
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if let practice {
                        if practice.finished { finished } else { practiceContent(practice) }
                    } else {
                        home
                    }
                }
                .id("yoga.content")
                .frame(maxWidth: 640)
                .padding(20)
                .frame(maxWidth: .infinity)
            }
            .onChange(of: practice?.stepIndex) { _, _ in
                reader.scrollTo("yoga.content", anchor: .top)
                headingFocused = practice != nil
            }
        }
        .navigationTitle(title(practice?.option.titleKey ?? "yoga.title"))
        .navigationBarBackButtonHidden(practice != nil)
        .onAppear {
            reload()
            guard !restored else { return }
            restored = true
            if let position {
                practice = YogaPractice(activity: position, settings: record.settings, conditions: conditions)
            }
        }
        .onChange(of: owner) { _, _ in
            leave()
            reload()
        }
        .onChange(of: practice?.activity) { _, value in
            position = value
            UIApplication.shared.isIdleTimerDisabled = value != nil
        }
        .onReceive(clock) { now in tick(now) }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
            speech.stopSpeaking(at: .immediate)
        }
    }

    // MARK: Choices

    @ViewBuilder private var home: some View {
        title("yoga.intro").font(.body)
        if let paceNote {
            Text(paceNote)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("yoga-pace-note")
        }
        if !record.history.isEmpty {
            let week = YogaWeek(history: record.history, today: Date())
            VStack(alignment: .leading, spacing: 8) {
                title("yoga.week").font(.headline).accessibilityAddTraits(.isHeader)
                Text("yoga.week.value \(week.sessions) \(week.minutes)", tableName: "Yoga")
                    .accessibilityIdentifier("yoga-week")
                if week.streak > 1 {
                    Text("yoga.streak \(week.streak)", tableName: "Yoga").foregroundStyle(.secondary)
                }
                if let last = YogaOption(rawValue: record.last ?? "") {
                    Button { start(last) } label: {
                        Text("yoga.again \(localized(last.titleKey))", tableName: "Yoga")
                            .multilineTextAlignment(.leading)
                            .padding(.vertical, 6)
                    }
                    .buttonStyle(SignalButtonStyle())
                    .accessibilityIdentifier("yoga-again")
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12))
        }

        title("yoga.today").font(.headline).accessibilityAddTraits(.isHeader)
        VStack(alignment: .leading, spacing: 10) {
            Toggle(isOn: setting(\.chairOnly)) { title("yoga.chair.only") }
                .accessibilityIdentifier("yoga-chair-only")
            Toggle(isOn: setting(\.voice)) { title("yoga.voice") }
                .accessibilityIdentifier("yoga-voice")
            Toggle(isOn: setting(\.chime)) { title("yoga.chime") }
                .accessibilityIdentifier("yoga-chime")
            Picker(selection: setting(\.pace)) {
                ForEach(YogaPace.allCases, id: \.self) { pace in title(pace.labelKey).tag(pace) }
            } label: {
                Text("yoga.pace.label \(localized(record.settings.pace.labelKey))", tableName: "Yoga")
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("yoga-pace")
            if !conditions.isDisjoint(with: YogaPlan.adaptingConditions) {
                title("yoga.adapted.note").font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12))

        // One grouped list of sessions (DESIGN.md: rows, not cards).
        title("yoga.sessions").font(.headline).accessibilityAddTraits(.isHeader)
        VStack(spacing: 0) {
            ForEach(Array(YogaOption.allCases.enumerated()), id: \.element) { index, option in
                if index > 0 { Divider() }
                sessionRow(option)
            }
        }
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12))

        title("yoga.privacy").font(.footnote).foregroundStyle(.secondary)
    }

    private func sessionRow(_ option: YogaOption) -> some View {
        let steps = YogaPlan.steps(for: option, settings: record.settings, conditions: conditions)
        let minutes = (steps.reduce(0) { $0 + $1.seconds } + 30) / 60
        return Button { start(option) } label: {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    title(option.titleKey).font(.headline)
                    Text("yoga.length \(minutes) \(steps.count)", tableName: "Yoga").font(.subheadline)
                    title(option.setupKey).font(.subheadline).foregroundStyle(.secondary)
                    if option != .quiet && YogaPlan.adapted(option, steps) {
                        title("yoga.adapted").font(.subheadline)
                    }
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 8)
                Image(systemName: "chevron.right").foregroundStyle(.tertiary).accessibilityHidden(true)
            }
            .padding(16)
            .frame(minHeight: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint(Text("yoga.begin \(localized(option.titleKey))", tableName: "Yoga"))
        .accessibilityIdentifier("yoga-" + option.rawValue)
    }

    // MARK: Practice

    @ViewBuilder private func practiceContent(_ practice: YogaPractice) -> some View {
        if let step = practice.currentStep {
            let spec = step.pose.spec
            let seconds = Int(practice.left.rounded(.up))
            Text("yoga.step \(practice.stepIndex + 1) \(practice.steps.count)", tableName: "Yoga")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            if let figure = spec.figure {
                YogaFigure(points: figure, prop: spec.prop).frame(height: 150)
            }
            heading(spec.titleKey)
            title(spec.howKey).font(.body)
            if let easier = spec.easierKey {
                Text("yoga.easier \(localized(easier))", tableName: "Yoga").foregroundStyle(.secondary)
            }
            Text(String(format: "%d:%02d", seconds / 60, seconds % 60))
                .font(.system(size: 40, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .frame(maxWidth: .infinity)
                .accessibilityIdentifier("yoga-clock")
            if spec.sides && practice.switched {
                title("yoga.switch").frame(maxWidth: .infinity)
            }
            let resumeKey = spoken == practice.stepIndex || practice.stepIndex > 0 ? "yoga.resume" : "yoga.start"
            primary(practice.paused ? resumeKey : "yoga.pause", identifier: "yoga-pause", action: toggle)
            HStack(spacing: 10) {
                if practice.stepIndex > 0 {
                    Button(action: previous) { title("yoga.previous").frame(maxWidth: .infinity, minHeight: 44) }
                        .buttonStyle(.bordered)
                        .accessibilityIdentifier("yoga-previous")
                }
                let last = practice.stepIndex == practice.steps.count - 1
                Button(action: next) { title(last ? "yoga.finish" : "yoga.next").frame(maxWidth: .infinity, minHeight: 44) }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("yoga-next")
            }
            Button(action: leave) { title("yoga.end").frame(minHeight: 44) }
                .accessibilityIdentifier("yoga-end")
        }
    }

    @ViewBuilder private var finished: some View {
        heading("yoga.finished")
        if let doneMinutes {
            Text("yoga.done.minutes \(doneMinutes)", tableName: "Yoga")
        }
        title("yoga.feel")
        let pace = record.settings.pace
        feel("yoga.feel.easy", identifier: "yoga-feel-easy", pace: pace.longer)
        feel("yoga.feel.right", identifier: "yoga-feel-right", pace: pace)
        feel("yoga.feel.hard", identifier: "yoga-feel-hard", pace: pace.shorter)
        primary("yoga.choices", identifier: "yoga-return") { practice = nil }
    }

    private func feel(_ key: String, identifier: String, pace next: YogaPace) -> some View {
        Button {
            let kept = next == record.settings.pace
            record.settings.pace = next
            YogaStore.save(record, owner: owner)
            paceNote = String(format: localized(kept ? "yoga.pace.kept %@" : "yoga.pace.changed %@"), localized(next.labelKey))
            practice = nil
        } label: {
            title(key).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        }
        .buttonStyle(.bordered)
        .accessibilityIdentifier(identifier)
    }

    // MARK: Actions

    private func reload() {
        record = YogaStore.load(owner: owner)
        conditions = Set(StarterPreferencesStore.load(owner: owner).topics.map(\.rawValue))
    }

    private func setting<Value>(_ path: WritableKeyPath<YogaSettings, Value>) -> Binding<Value> {
        Binding {
            record.settings[keyPath: path]
        } set: { value in
            record.settings[keyPath: path] = value
            YogaStore.save(record, owner: owner)
        }
    }

    private func start(_ option: YogaOption) {
        paceNote = nil
        doneMinutes = nil
        spoken = -1
        lastTick = nil
        practice = YogaPractice(option: option, steps: YogaPlan.steps(for: option, settings: record.settings, conditions: conditions))
    }

    private func leave() {
        speech.stopSpeaking(at: .immediate)
        practice = nil
    }

    private func toggle() {
        lastTick = Date()
        practice?.toggle()
        if practice?.paused == false { announce() }
    }

    private func next() {
        practice?.next()
        advanced()
    }

    private func previous() {
        practice?.previous()
        advanced()
    }

    private func advanced() {
        guard let practice else { return }
        if practice.finished { finish(practice) } else if !practice.paused { announce() }
    }

    private func tick(_ now: Date) {
        guard var running = practice, !running.finished, !running.paused else {
            lastTick = nil
            return
        }
        // A suspended app does not count the time it was away.
        let elapsed = min(lastTick.map { now.timeIntervalSince($0) } ?? 0, 1)
        lastTick = now
        let event = running.tick(elapsed)
        practice = running
        switch event {
        case .switchSides:
            chime(long: false)
            speak(localized("yoga.switch"))
        case .stepDone:
            chime(long: true)
            advanced()
        case .none:
            break
        }
    }

    private func finish(_ practice: YogaPractice) {
        UIApplication.shared.isIdleTimerDisabled = false
        speech.stopSpeaking(at: .immediate)
        let seconds = Int(practice.active)
        if practice.counted, let start = practice.started {
            record = YogaStore.record(YogaEntry(at: start, option: practice.option.rawValue, seconds: seconds), owner: owner)
            doneMinutes = max(1, (seconds + 30) / 60)
        } else {
            doneMinutes = nil
        }
    }

    private func announce() {
        guard let practice, let step = practice.currentStep, spoken != practice.stepIndex else { return }
        spoken = practice.stepIndex
        speak(localized(step.pose.spec.titleKey) + ". " + localized(step.pose.spec.howKey))
    }

    private func speak(_ words: String) {
        guard record.settings.voice, UIApplication.shared.applicationState == .active else { return }
        speech.stopSpeaking(at: .immediate)
        let utterance = AVSpeechUtterance(string: words)
        utterance.voice = AVSpeechSynthesisVoice(language: language == "bg" ? "bg-BG" : "en-US")
        speech.speak(utterance)
    }

    private func chime(long: Bool) {
        guard record.settings.chime else { return }
        AudioServicesPlaySystemSound(long ? 1057 : 1104)
        UINotificationFeedbackGenerator().notificationOccurred(long ? .success : .warning)
    }

    // MARK: Text

    private var language: String { locale.language.languageCode?.identifier == "bg" ? "bg" : "en" }

    private func localized(_ key: String) -> String {
        let bundle = Bundle.main.path(forResource: language, ofType: "lproj").flatMap(Bundle.init(path:)) ?? .main
        return bundle.localizedString(forKey: key, value: nil, table: "Yoga")
    }

    private func heading(_ key: String) -> some View {
        title(key)
            .font(.headline)
            .accessibilityAddTraits(.isHeader)
            .accessibilityFocused($headingFocused)
    }

    private func primary(_ key: String, identifier: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            title(key)
                .multilineTextAlignment(.leading)
                .padding(.vertical, 6)
        }
        .buttonStyle(SignalButtonStyle())
        .accessibilityIdentifier(identifier)
    }

    private func title(_ key: String) -> Text {
        Text(LocalizedStringKey(key), tableName: "Yoga")
    }
}
