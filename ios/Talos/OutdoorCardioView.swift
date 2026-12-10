import SwiftUI
import TalosCore
import UIKit

@MainActor
struct OutdoorCardioView: View {
    @Environment(ClubAccount.self) private var account
    @Environment(\.locale) private var locale
    @Environment(\.openURL) private var openURL
    @AppStorage("cardio.activity") private var preferredActivity = OutdoorCardioActivity.run.rawValue
    @State private var recorder = OutdoorCardioRecorder.shared
    @State private var confirmsDiscard = false

    private var activity: Binding<OutdoorCardioActivity> {
        Binding(get: { OutdoorCardioActivity(rawValue: preferredActivity) ?? .run },
                set: { preferredActivity = $0.rawValue })
    }

    var body: some View {
        List {
            Section {
                NavigationLink { PhoneWalkView() } label: { outdoorCardioText("phoneWalk.title") }
                    .accessibilityIdentifier("phone-walk-link")
            } footer: { outdoorCardioText("phoneWalk.entry") }
            if recorder.sessionID == account.sessionID {
                if recorder.isRecording {
                    active
                } else {
                    permission
                    if let result = recorder.result { summary(result) }
                    setup
                }
                notices
            } else {
                ProgressView()
            }
        }
        .navigationTitle(outdoorCardioText("cardio.title"))
        .navigationBarTitleDisplayMode(.inline)
        .privacySensitive()
        .task(id: account.sessionID) { recorder.selectSession(account) }
        .alert(outdoorCardioText("cardio.discard"), isPresented: $confirmsDiscard) {
            Button(role: .destructive) { recorder.discard() } label: { outdoorCardioText("cardio.delete") }
            Button(role: .cancel) {} label: { outdoorCardioText("cardio.cancel") }
        } message: { outdoorCardioText("cardio.discardConfirm") }
    }

    private var setup: some View {
        Section {
            Picker(selection: activity) {
                ForEach(OutdoorCardioActivity.allCases, id: \.self) { activity in
                    activityText(activity).tag(activity)
                }
            } label: { outdoorCardioText("cardio.activity") }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("cardio-activity")
            if recorder.access == .ready || recorder.access == .request {
                Button {
                    recorder.start(activity.wrappedValue)
                } label: {
                    let key: LocalizedStringKey = if recorder.access == .request { "cardio.allow" }
                    else if recorder.result != nil { "cardio.replace" }
                    else { "cardio.start" }
                    outdoorCardioText(key).frame(minHeight: 44)
                }
                .disabled(recorder.isUploading)
                .accessibilityIdentifier("cardio-start")
            }
        } footer: {
            outdoorCardioText("cardio.privacy")
        }
    }

    @ViewBuilder private var permission: some View {
        switch recorder.access {
        case .request:
            outdoorCardioText("cardio.permission")
        case .blocked, .approximate:
            Section {
                outdoorCardioText(recorder.access == .approximate ? "cardio.approximate" : "cardio.blocked")
                Button {
                    if let settings = URL(string: UIApplication.openSettingsURLString) { openURL(settings) }
                } label: { outdoorCardioText("cardio.settings") }
                    .accessibilityIdentifier("cardio-settings")
            }
        case .restricted:
            outdoorCardioText("cardio.restricted")
        case .ready:
            EmptyView()
        }
    }

    private var active: some View {
        Section {
            TimelineView(.periodic(from: .now, by: 1)) { _ in
                if let (metrics, elapsed, signal) = recorder.live() {
                    VStack(alignment: .leading, spacing: 10) {
                        readings(metrics, elapsed: elapsed)
                        switch signal {
                        case .waiting: outdoorCardioText("cardio.waiting")
                        case .weak:
                            outdoorCardioText("cardio.weak")
                            Button { recorder.retryGPS() } label: { outdoorCardioText("cardio.retryGPS") }
                                .buttonStyle(.borderless)
                                .accessibilityIdentifier("cardio-retry-gps")
                        case .good(let accuracy):
                            outdoorCardioText("cardio.accuracy \(number(accuracy, digits: 0))")
                        }
                    }
                }
            }
            Button { recorder.stop() } label: { outdoorCardioText("cardio.stop").frame(minHeight: 44) }
                .accessibilityIdentifier("cardio-stop")
        } header: {
            outdoorCardioText("cardio.recording")
        } footer: {
            outdoorCardioText("cardio.background")
        }
    }

    @ViewBuilder private func summary(_ item: OutdoorCardioResult) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 10) { readings(item.metrics) }
            if recorder.route.contains(where: { $0.count > 1 }) {
                OutdoorCardioRoutePreview(route: recorder.route)
                    .frame(height: 130)
                    .accessibilityLabel(outdoorCardioText("cardio.routePreview"))
            }
            if recorder.isUploading {
                ProgressView { outdoorCardioText("cardio.sending") }
            } else {
                if account.session?.user.role == "athlete", recorder.isStored {
                    Button { recorder.send(account) } label: { outdoorCardioText("cardio.save") }
                        .accessibilityIdentifier("cardio-save")
                }
                Button(role: .destructive) { confirmsDiscard = true } label: { outdoorCardioText("cardio.discard") }
                    .accessibilityIdentifier("cardio-discard")
            }
        } header: {
            outdoorCardioText("cardio.summary")
        } footer: {
            if recorder.isStored, account.session?.user.role != "athlete" { outdoorCardioText("cardio.deviceOnly") }
        }
        if !item.metrics.splits.isEmpty {
            Section {
                ForEach(Array(item.metrics.splits.enumerated()), id: \.offset) { index, split in
                    LabeledContent {
                        Text(verbatim: time(Int(split))).monospacedDigit()
                    } label: { outdoorCardioText("cardio.split \(index + 1)") }
                }
            } header: { outdoorCardioText("cardio.splits") }
        }
    }

    @ViewBuilder private func readings(_ metrics: OutdoorCardioTrack.Metrics, elapsed: Int? = nil) -> some View {
        activityText(metrics.activity).font(.headline)
        outdoorCardioText("cardio.km \(number(metrics.distance / 1_000, digits: 2))")
            .font(.largeTitle.monospacedDigit().weight(.medium))
            .accessibilityIdentifier("cardio-distance")
        LabeledContent {
            Text(verbatim: time(elapsed ?? metrics.duration)).monospacedDigit()
                .accessibilityIdentifier("cardio-time")
        } label: { outdoorCardioText("cardio.elapsed") }
        LabeledContent {
            if let pace = metrics.pace, pace.isFinite, pace < Double(Int32.max) {
                outdoorCardioText("cardio.perKm \(time(Int(pace)))").monospacedDigit()
            } else {
                Text("—")
            }
        } label: { outdoorCardioText("cardio.pace") }
        LabeledContent {
            outdoorCardioText("cardio.speedUnit \(number(metrics.averageSpeedKilometersPerHour, digits: 1))")
                .monospacedDigit()
        } label: { outdoorCardioText("cardio.speed") }
    }

    @ViewBuilder private var notices: some View {
        switch recorder.notice {
        case .disk:
            Section {
                outdoorCardioText("cardio.disk")
                if !recorder.isStored {
                    Button {
                        if recorder.result != nil { recorder.storeResult() }
                        else { recorder.loadSavedResult() }
                    } label: { outdoorCardioText("cardio.retry") }
                }
            }
        case .invalid: outdoorCardioText("cardio.invalid")
        case .rejected: outdoorCardioText("cardio.rejected")
        case .offline: outdoorCardioText("cardio.offline")
        case .saved: outdoorCardioText("cardio.saved")
        case .erased: outdoorCardioText("cardio.erased")
        case nil: EmptyView()
        }
    }

    private func activityText(_ activity: OutdoorCardioActivity) -> Text {
        switch activity {
        case .run: outdoorCardioText("cardio.run")
        case .walk: outdoorCardioText("cardio.walk")
        case .cycle: outdoorCardioText("cardio.cycle")
        }
    }

    private func number(_ number: Double, digits: Int) -> String {
        number.formatted(.number.precision(.fractionLength(digits)).locale(locale))
    }

    private func time(_ seconds: Int) -> String {
        let fields = DateComponentsFormatter()
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = locale
        fields.calendar = calendar
        fields.allowedUnits = seconds >= 3_600 ? [.hour, .minute, .second] : [.minute, .second]
        fields.unitsStyle = .positional
        fields.zeroFormattingBehavior = .pad
        return fields.string(from: Double(seconds)) ?? "—"
    }
}

private struct OutdoorCardioRoutePreview: View {
    let route: [[OutdoorCardioTrack.Fix]]

    var body: some View {
        Canvas { context, size in
            guard let origin = route.first?.first else { return }
            let segments = route.map { segment in
                segment.map { fix in
                    let longitude = (fix.longitude - origin.longitude).remainder(dividingBy: 360)
                    let latitude = fix.latitude - origin.latitude
                    return CGPoint(x: longitude * cos(origin.latitude * .pi / 180), y: -latitude)
                }
            }
            let points = segments.flatMap { $0 }
            guard let minX = points.map(\.x).min(), let minY = points.map(\.y).min(),
                  let maxX = points.map(\.x).max(), let maxY = points.map(\.y).max() else { return }
            let inset: CGFloat = 12
            let scale = min(max(size.width - 2 * inset, 1) / max(maxX - minX, 0.000_001),
                            max(size.height - 2 * inset, 1) / max(maxY - minY, 0.000_001))
            let left = (size.width - (maxX - minX) * scale) / 2
            let top = (size.height - (maxY - minY) * scale) / 2
            var path = Path()
            for segment in segments where segment.count > 1 {
                for (index, point) in segment.enumerated() {
                    let projected = CGPoint(x: left + (point.x - minX) * scale, y: top + (point.y - minY) * scale)
                    if index == 0 { path.move(to: projected) }
                    else { path.addLine(to: projected) }
                }
            }
            context.stroke(path, with: .foreground, style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
        }
    }
}

func outdoorCardioText(_ key: LocalizedStringKey) -> Text {
    Text(key, tableName: "OutdoorCardio")
}
