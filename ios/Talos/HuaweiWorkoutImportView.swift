import SwiftUI
import TalosCore
import UniformTypeIdentifiers

@MainActor
struct HuaweiWorkoutImportView: View {
    private enum Failure { case tooLarge, unreadable, nothingUsable }

    @Environment(ClubAccount.self) private var account
    @State private var choosing = false
    @State private var result: HuaweiMotionExport.Result?
    @State private var failure: Failure?
    @State private var reading = false

    var body: some View {
        List {
            Section {
                Button { choosing = true } label: { text("huawei.choose") }
                    .disabled(reading || account.session?.user.role != "athlete")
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
                    NavigationLink { HealthWorkoutImportView(workouts: result.workouts) } label: {
                        text("huawei.review")
                    }
                } footer: {
                    text("huawei.recent")
                }
                .privacySensitive()
            }
        }
        .navigationTitle(text("huawei.title"))
        .fileImporter(isPresented: $choosing, allowedContentTypes: [.json]) { picked in
            guard case .success(let url) = picked else { return }
            load(url, owner: account.sessionID)
        }
        .onChange(of: account.sessionID) { _, _ in
            result = nil
            failure = nil
            reading = false
        }
    }

    private func load(_ url: URL, owner: UUID) {
        result = nil
        failure = nil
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
            guard account.sessionID == owner else { return }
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
