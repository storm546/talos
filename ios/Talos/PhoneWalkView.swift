import SwiftUI
import TalosCore
import UIKit

@MainActor
struct PhoneWalkView: View {
    @Environment(ClubAccount.self) private var account
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @State private var recorder = PhoneWalkRecorder.shared
    @State private var confirmCancel = false
    @State private var canMark = false

    private var current: Bool {
        recorder.sessionID == account.sessionID && recorder.owner == account.session?.owner
    }

    var body: some View {
        List {
            if current {
                if recorder.diskError {
                    outdoorCardioText("phoneWalk.storage")
                    Button { appeared() } label: { outdoorCardioText("cardio.retry") }
                } else {
                    if let active = recorder.record.active { recording(active) }
                    else { setup }
                    if let last = recorder.record.last { review(last) }
                }
            } else { ProgressView() }
        }
        .navigationTitle(outdoorCardioText("phoneWalk.title"))
        .navigationBarTitleDisplayMode(.inline)
        .privacySensitive()
        .onAppear(perform: appeared)
        .onDisappear { recorder.stopWatching() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { appeared() }
            else { recorder.stopWatching() }
        }
        .onChange(of: account.sessionID) { _, _ in confirmCancel = false; appeared() }
        .onChange(of: recorder.record.last?.walk.id) { _, _ in refreshIntention() }
        .onReceive(NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)) { _ in refreshIntention() }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in refreshIntention() }
        .confirmationDialog(outdoorCardioText("phoneWalk.cancelConfirm"), isPresented: $confirmCancel,
                            titleVisibility: .visible) {
            Button(role: .destructive) {
                if current { recorder.cancel() }
            } label: { outdoorCardioText("phoneWalk.discard") }
            Button(role: .cancel) {} label: { outdoorCardioText("phoneWalk.keep") }
        }
    }

    private func appeared() {
        recorder.select(owner: account.session?.owner, session: account.sessionID)
        recorder.reload()
        recorder.watch()
        refreshIntention()
    }

    private var setup: some View {
        Section {
            switch recorder.access {
            case .available, .request:
                Button {
                    if current { recorder.start() }
                } label: { outdoorCardioText("phoneWalk.start") }
                .accessibilityIdentifier("phone-walk-start")
            case .denied:
                reading(.denied)
                settings
            case .unavailable:
                reading(.unavailable)
            }
        } footer: { outdoorCardioText("phoneWalk.privacy") }
    }

    private func recording(_ walk: PhoneWalk) -> some View {
        Section {
            dated("phoneWalk.started", walk.start)
            if let end = walk.end { dated("phoneWalk.stopped", end) }
            else if recorder.isLive(walk) {
                LabeledContent { Text(walk.start, style: .timer).monospacedDigit() }
                    label: { outdoorCardioText("cardio.elapsed") }
                reading(recorder.liveReading)
                if recorder.liveReading == .denied { settings }
            } else { reading(.noReading) }
            if recorder.finishing { ProgressView { outdoorCardioText("phoneWalk.reading") } }
            else {
                Button {
                    if current { recorder.finish() }
                } label: { outdoorCardioText("phoneWalk.finish") }
                .accessibilityIdentifier("phone-walk-finish")
            }
            Button(role: .destructive) { confirmCancel = true } label: { outdoorCardioText("phoneWalk.cancel") }
                .accessibilityIdentifier("phone-walk-cancel")
        } header: { outdoorCardioText("phoneWalk.current") }
          footer: { outdoorCardioText("phoneWalk.activeHelp") }
    }

    private func review(_ last: PhoneWalkRecorder.Result) -> some View {
        Section {
            dated("phoneWalk.started", last.walk.start)
            if let end = last.walk.end { dated("phoneWalk.stopped", end) }
            reading(last.reading)
            if canMark {
                Button {
                    guard current, recorder.record.last?.walk.id == last.walk.id else { return }
                    last.walk.completeIntention(owner: recorder.owner, now: .now)
                    refreshIntention()
                } label: { outdoorCardioText("phoneWalk.mark") }
                .accessibilityIdentifier("phone-walk-mark")
            }
        } header: { outdoorCardioText("phoneWalk.last") }
    }

    private func refreshIntention() {
        canMark = current && recorder.record.last?.walk.canCompleteIntention(owner: recorder.owner, now: .now) == true
    }

    private func dated(_ label: LocalizedStringKey, _ date: Date) -> some View {
        LabeledContent { Text(date, format: .dateTime.day().month(.abbreviated).hour().minute()) }
            label: { outdoorCardioText(label) }
    }

    @ViewBuilder private func reading(_ value: PhoneWalk.Reading) -> some View {
        switch value {
        case .steps(let steps):
            LabeledContent { Text(steps, format: .number).monospacedDigit() }
                label: { outdoorCardioText("phoneWalk.steps") }
                .accessibilityIdentifier("phone-walk-steps")
        case .noReading: outdoorCardioText("phoneWalk.noReading")
        case .denied: outdoorCardioText("phoneWalk.denied")
        case .unavailable: outdoorCardioText("phoneWalk.unavailable")
        }
    }

    private var settings: some View {
        Button {
            if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
        } label: { outdoorCardioText("cardio.settings") }
    }
}
