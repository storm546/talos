import SwiftUI
import TalosCore
import UniformTypeIdentifiers

@MainActor
struct HuaweiWorkoutImportView: View {
    private enum Failure { case tooLarge, unreadable, nothingUsable }

    private static let pageSize = 20

    @Environment(ClubAccount.self) private var account
    @Environment(\.scenePhase) private var scenePhase
    @State private var choosing = false
    @State private var picked = Set<UUID>()
    @State private var confirmsSave = false
    @State private var confirmsClear = false
    @State private var saved: [HuaweiLocalHistory.Entry] = []
    @State private var shown = HuaweiWorkoutImportView.pageSize
    @State private var storeFailed = false
    @State private var result: HuaweiMotionExport.Result?
    @State private var failure: Failure?
    @State private var reading = false

    var body: some View {
        List {
            Section {
                Button { choosing = true } label: { text("huawei.choose") }
                    .disabled(reading)
                if reading { ProgressView { text("huawei.reading") } }
                switch failure {
                case .tooLarge: text("huawei.tooLarge")
                case .unreadable: text("huawei.unreadable")
                case .nothingUsable: text("huawei.nothingUsable")
                case nil: EmptyView()
                }
            } footer: {
                text("huawei.note")
            }
            if let result {
                Section {
                    text("huawei.found \(result.workouts.count)")
                    if result.skipped > 0 { text("huawei.skipped \(result.skipped)") }
                    ForEach(result.workouts.prefix(shown)) { workout in
                        Toggle(isOn: Binding(get: { picked.contains(workout.id) }, set: { on in
                            if on { picked.insert(workout.id) } else { picked.remove(workout.id) }
                        })) {
                            HStack {
                                Text(workout.start, format: .dateTime.day().month(.abbreviated).year().hour().minute())
                                Spacer()
                                text("huawei.minutes \(Int(workout.duration / 60))")
                            }
                        }
                    }
                    if shown < result.workouts.count {
                        Button { shown += Self.pageSize } label: { text("huawei.more") }
                    }
                    Button { confirmsSave = true } label: { text("huawei.save \(picked.count)") }
                        .disabled(picked.isEmpty)
                    if account.session?.user.role == "athlete" {
                        NavigationLink { HealthWorkoutImportView(workouts: result.workouts) } label: {
                            text("huawei.review")
                        }
                    }
                } footer: {
                    text("huawei.recent")
                }
                .privacySensitive()
            }
            Section {
                if storeFailed { text("huawei.storeFailed") }
                text("huawei.week \(HuaweiLocalHistory.minutes(saved))")
                ForEach(saved.prefix(shownSaved)) { entry in
                    HStack {
                        Text(entry.start, format: .dateTime.day().month(.abbreviated).year().hour().minute())
                        Spacer()
                        text("huawei.minutes \(Int(entry.duration / 60))")
                    }
                }
                if shownSaved < saved.count {
                    Button { shownSaved += Self.pageSize } label: { text("huawei.more") }
                }
                if !saved.isEmpty {
                    Button(role: .destructive) { confirmsClear = true } label: { text("huawei.clear") }
                }
            } header: {
                text("huawei.history")
            } footer: {
                text("huawei.historyNote")
            }
            .privacySensitive()
        }
        .confirmationDialog(text("huawei.saveConfirm"), isPresented: $confirmsSave, titleVisibility: .visible) {
            Button { saveSelected() } label: { text("huawei.saveAction") }
        } message: { text("huawei.saveNote") }
        .confirmationDialog(text("huawei.clearConfirm"), isPresented: $confirmsClear, titleVisibility: .visible) {
            Button(role: .destructive) { clearSaved() } label: { text("huawei.clear") }
        }
        .onAppear(perform: reloadSaved)
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { dropFile() }
        }
        .navigationTitle(text("huawei.title"))
        .fileImporter(isPresented: $choosing, allowedContentTypes: [.json]) { picked in
            guard case .success(let url) = picked else { return }
            load(url, owner: account.sessionID)
        }
        .onChange(of: account.sessionID) { _, _ in
            dropFile()
            reading = false
            reloadSaved()
        }
    }

    @State private var shownSaved = HuaweiWorkoutImportView.pageSize

    private func dropFile() {
        result = nil
        failure = nil
        picked = []
        shown = Self.pageSize
        confirmsSave = false
        confirmsClear = false
    }

    private func history() throws -> HuaweiLocalHistory {
        HuaweiLocalHistory(file: try StrengthWorkoutStore.protectedFile(
            in: "HuaweiHistory", owner: HuaweiLocalHistory.ownerKey(account.session?.owner)))
    }

    private func reloadSaved() {
        shownSaved = Self.pageSize
        do { saved = try history().entries(); storeFailed = false } catch { saved = []; storeFailed = true }
    }

    private func saveSelected() {
        guard let result else { return }
        let chosen = result.workouts.filter { picked.contains($0.id) }
        do { try history().add(chosen); storeFailed = false } catch { storeFailed = true }
        picked = []
        reloadSaved()
    }

    private func clearSaved() {
        do { try history().clear(); storeFailed = false } catch { storeFailed = true }
        reloadSaved()
    }

    private func load(_ url: URL, owner: UUID) {
        dropFile()
        reading = true
        Task {
            let outcome = await Task.detached { () -> Swift.Result<HuaweiMotionExport.Result, HuaweiMotionExport.ParseError> in
                guard url.startAccessingSecurityScopedResource() else { return .failure(.notJSON) }
                defer { url.stopAccessingSecurityScopedResource() }
                if let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize,
                   size > HuaweiMotionExport.maxBytes { return .failure(.tooLarge) }
                guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { return .failure(.notJSON) }
                do { return .success(try HuaweiMotionExport.parse(data)) } catch let error as HuaweiMotionExport.ParseError {
                    return .failure(error)
                } catch { return .failure(.notJSON) }
            }.value
            guard account.sessionID == owner, scenePhase == .active else { reading = false; return }
            reading = false
            switch outcome {
            case .success(let parsed): result = parsed
            case .failure(.tooLarge): failure = .tooLarge
            case .failure(.nothingUsable): failure = .nothingUsable
            case .failure: failure = .unreadable
            }
        }
    }

    private func text(_ key: LocalizedStringKey) -> Text { Text(key, tableName: "Health") }
}
