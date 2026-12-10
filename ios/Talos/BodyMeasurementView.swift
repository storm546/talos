import SwiftUI
import TalosCore

@MainActor
struct BodyMeasurementView: View {
    @Environment(ClubAccount.self) private var account

    var body: some View {
        Group {
            if let session = account.session, session.user.role == "athlete" {
                BodyMeasurementHistory(session: session, owner: account.sessionID)
                    .id(account.sessionID)
            }
        }
        .navigationTitle(bodyMeasurementText("bodyMeasurement.title"))
        .navigationBarTitleDisplayMode(.inline)
        .privacySensitive()
    }
}

@MainActor
private struct BodyMeasurementHistory: View {
    let session: ClubSession
    let owner: UUID

    @Environment(ClubAccount.self) private var account
    @Environment(\.locale) private var locale
    @Environment(\.scenePhase) private var scenePhase
    @State private var records: [BodyMeasurement.Record] = []
    @State private var revision = 0
    @State private var nextOffset: Int?
    @State private var hasLoaded = false
    @State private var loadedRequest: UUID?
    @State private var loadFailed = false
    @State private var loadMore: Task<Void, Never>?
    @State private var adding = false
    @State private var saved = false

    var body: some View {
        List {
            if saved {
                bodyMeasurementText("bodyMeasurement.saved")
                    .foregroundStyle(.secondary)
            }
            if loadFailed {
                Section {
                    bodyMeasurementText("bodyMeasurement.loadFailed").foregroundStyle(.secondary)
                    Button { revision += 1 } label: { Text("common.retry") }
                }
            }
            if loadedRequest != nil && records.isEmpty {
                ProgressView { bodyMeasurementText("bodyMeasurement.loading") }
            }
            if hasLoaded && !loadFailed && records.isEmpty {
                bodyMeasurementText("bodyMeasurement.empty").foregroundStyle(.secondary)
            }
            if let latest = records.first(where: { $0.estimate != nil }), let estimate = latest.estimate {
                Section {
                    estimateValue(estimate).font(.title2.bold())
                    if let first = records.last(where: { $0.estimate != nil }), let earlier = first.estimate,
                       let firstDate = first.date, let latestDate = latest.date, talosDay(firstDate) != talosDay(latestDate) {
                        let date = firstDate.formatted(.dateTime.year().month(.abbreviated).day().locale(locale))
                        let change = (estimate.percent - earlier.percent).formatted(
                            .number.sign(strategy: .always(includingZero: false)).precision(.fractionLength(1)).locale(locale))
                        bodyMeasurementText("bodyMeasurement.change \(change) \(date)")
                    }
                } header: {
                    bodyMeasurementText("bodyMeasurement.estimate")
                } footer: {
                    bodyMeasurementText("bodyMeasurement.estimateNote")
                }
            }
            if !records.isEmpty {
                Section {
                    ForEach(records) { record in recordRow(record) }
                    if let nextOffset {
                        Button {
                            loadMore = Task { await load(offset: nextOffset) }
                        } label: {
                            bodyMeasurementText("bodyMeasurement.more")
                        }
                        .disabled(loadedRequest != nil)
                    }
                } header: {
                    bodyMeasurementText("bodyMeasurement.history")
                }
            }
            BodyProgressPhotos(session: session, owner: owner)
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { saved = false; adding = true } label: { bodyMeasurementText("bodyMeasurement.add") }
                    .accessibilityIdentifier("body-measurement-add")
            }
        }
        .sheet(isPresented: $adding) {
            BodyMeasurementForm(session: session, owner: owner) {
                saved = true
                revision += 1
            }
        }
        .task(id: revision) { await load(offset: 0) }
        .refreshable { await load(offset: 0) }
        .onDisappear { loadMore?.cancel() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { revision += 1 }
        }
    }

    private func recordRow(_ record: BodyMeasurement.Record) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            if let date = record.date {
                Text(date, format: .dateTime.year().month(.abbreviated).day().hour().minute().locale(locale))
                    .font(.headline)
            }
            ForEach(BodyMeasurement.Girth.allCases) { girth in
                if let cm = record[girth] {
                    let value = cm.formatted(.number.precision(.fractionLength(0...2)).locale(locale))
                    LabeledContent {
                        bodyMeasurementText("bodyMeasurement.cm \(value)").monospacedDigit()
                    } label: {
                        bodyMeasurementText(girthLabel(girth))
                    }
                }
            }
            if let estimate = record.estimate { estimateValue(estimate).font(.subheadline) }
        }
        .accessibilityElement(children: .combine)
    }

    private func estimateValue(_ estimate: BodyMeasurement.Estimate) -> Text {
        let percent = estimate.percent.formatted(.number.precision(.fractionLength(1)).locale(locale))
        let error = estimate.typicalError.formatted(.number.precision(.fractionLength(1)).locale(locale))
        return bodyMeasurementText("bodyMeasurement.estimateValue \(percent) \(error)")
    }

    private func load(offset: Int) async {
        guard account.sessionID == owner else { return }
        if offset == 0 { loadMore?.cancel() }
        let request = UUID()
        loadedRequest = request
        loadFailed = false
        defer { if loadedRequest == request { loadedRequest = nil } }
        do {
            let page = try await ClubAPI(server: session.server).bodyMeasurements(session: session, offset: offset)
            guard !Task.isCancelled, account.sessionID == owner, loadedRequest == request else { return }
            if offset == 0 {
                records = page
            } else {
                let seen = Set(records.map(\.id))
                records.append(contentsOf: page.filter { !seen.contains($0.id) })
            }
            hasLoaded = true
            nextOffset = page.count == BodyMeasurement.pageSize ? offset + page.count : nil
        } catch {
            guard !Task.isCancelled, account.sessionID == owner, loadedRequest == request else { return }
            if error as? ClubError == .http(401) { try? account.expire(owner) }
            loadFailed = true
        }
    }
}

func bodyMeasurementText(_ key: LocalizedStringKey) -> Text { Text(key, tableName: "BodyMeasurement") }

func girthLabel(_ girth: BodyMeasurement.Girth) -> LocalizedStringKey {
    switch girth {
    case .waist: "bodyMeasurement.waist"
    case .neck: "bodyMeasurement.neck"
    case .hip: "bodyMeasurement.hip"
    case .chest: "bodyMeasurement.chest"
    case .arm: "bodyMeasurement.arm"
    case .thigh: "bodyMeasurement.thigh"
    }
}
