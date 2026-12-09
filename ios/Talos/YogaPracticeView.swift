import SwiftUI
import TalosCore

struct YogaPracticeView: View {
    @SceneStorage("training.yoga.position") private var position: String?
    @AccessibilityFocusState private var headingFocused: Bool
    @State private var practice: YogaPractice?
    @State private var restored = false

    var body: some View {
        ScrollViewReader { reader in
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    if let practice {
                        practiceContent(practice)
                    } else {
                        choices
                    }
                }
                .id("yoga.content")
                .frame(maxWidth: 640)
                .padding(20)
                .frame(maxWidth: .infinity)
            }
            .onChange(of: practice) { _, value in
                position = value?.activity
                reader.scrollTo("yoga.content", anchor: .top)
                headingFocused = value != nil
            }
        }
        .navigationTitle(title(practice?.option.titleKey ?? "yoga.title"))
        .navigationBarBackButtonHidden(practice != nil)
        .onAppear {
            guard !restored else { return }
            restored = true
            if let position { practice = YogaPractice(activity: position) }
        }
    }

    @ViewBuilder private var choices: some View {
        title("yoga.intro")
            .font(.body)
        ForEach(YogaPractice.Option.allCases) { option in
            VStack(alignment: .leading, spacing: 10) {
                title(option.titleKey)
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                title(option.setupKey)
                    .foregroundStyle(.secondary)
                Button {
                    practice = YogaPractice(option: option)
                } label: {
                    Text("yoga.begin \(title(option.titleKey))", tableName: "Yoga")
                        .multilineTextAlignment(.leading)
                        .padding(.vertical, 6)
                }
                .buttonStyle(SignalButtonStyle())
                .accessibilityIdentifier("yoga-" + option.rawValue)
            }
        }
        title("yoga.privacy")
            .font(.footnote)
            .foregroundStyle(.secondary)
    }

    @ViewBuilder private func practiceContent(_ practice: YogaPractice) -> some View {
        if practice.finished {
            heading("yoga.finished")
            primary("yoga.choices", identifier: "yoga-return") { self.practice = nil }
        } else if practice.option.showsAllCues {
            heading("yoga.standing.preview")
            ForEach(Array(practice.option.cues.enumerated()), id: \.offset) { _, cue in
                instruction(cue, focus: false)
            }
            primary("yoga.finish", identifier: "yoga-next", action: next)
            end
        } else if let cue = practice.currentCue {
            let nextKey = practice.stepIndex == practice.option.cues.count - 1 ? "yoga.finish" : "yoga.next"
            Text("yoga.step \(practice.stepIndex + 1) \(practice.option.cues.count)", tableName: "Yoga")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            instruction(cue, focus: true)
            VStack(alignment: .leading, spacing: 8) {
                primary(nextKey, identifier: "yoga-next", action: next)
                Button { next() } label: { title("yoga.skip").frame(minHeight: 44) }
                    .accessibilityIdentifier("yoga-skip")
                if practice.stepIndex > 0 {
                    Button { self.practice?.previous() } label: { title("yoga.previous").frame(minHeight: 44) }
                        .accessibilityIdentifier("yoga-previous")
                }
                end
            }
        }
    }

    private func instruction(_ cue: YogaPractice.Cue, focus: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if focus {
                heading(cue.titleKey)
            } else {
                title(cue.titleKey)
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
            }
            title(cue.instructionKey).font(.body)
        }
    }

    private var end: some View {
        Button {
            practice = nil
        } label: {
            title("yoga.end").frame(minHeight: 44)
        }
        .accessibilityIdentifier("yoga-end")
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

    private func next() {
        practice?.next()
    }

    private func title(_ key: String) -> Text {
        Text(LocalizedStringKey(key), tableName: "Yoga")
    }
}
