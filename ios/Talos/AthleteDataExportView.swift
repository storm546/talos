import SwiftUI
import TalosCore
import UniformTypeIdentifiers

struct AthleteDataExportDocument: FileDocument {
    static let readableContentTypes: [UTType] = [.json]
    let data: Data

    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

@MainActor
struct AthleteDataExportView: View {
    @Environment(ClubAccount.self) private var account

    var body: some View {
        Group {
            if let session = account.session, session.user.role == "athlete" {
                AthleteDataExportContent(session: session, sessionID: account.sessionID)
                    .id(account.sessionID)
            } else {
                List { Text("export.athleteRequired", tableName: "AthleteDataExport") }
            }
        }
        .navigationTitle(Text("export.title", tableName: "AthleteDataExport"))
        .navigationBarTitleDisplayMode(.inline)
        .privacySensitive()
    }
}

@MainActor
private struct AthleteDataExportContent: View {
    let session: ClubSession
    let sessionID: UUID

    @Environment(ClubAccount.self) private var account
    @State private var task: Task<Void, Never>?
    @State private var payload: Data?
    @State private var presenting = false
    @State private var failed = false
    @State private var saved = false

    var body: some View {
        List {
            Section {
                Text("export.intro", tableName: "AthleteDataExport")
                Button(action: start) {
                    Text("export.action", tableName: "AthleteDataExport")
                }
                .disabled(task != nil)
                .accessibilityIdentifier("profile-export-data")
                if task != nil {
                    ProgressView { Text("export.preparing", tableName: "AthleteDataExport") }
                }
                if failed {
                    Text("export.failed", tableName: "AthleteDataExport").foregroundStyle(.red)
                }
                if saved {
                    Text("export.saved", tableName: "AthleteDataExport").foregroundStyle(.secondary)
                }
            }
        }
        .fileExporter(isPresented: $presenting,
                      document: payload.map(AthleteDataExportDocument.init(data:)),
                      contentType: .json,
                      defaultFilename: "talos-data-export") { result in
            if case .success = result { saved = true } else if case .failure(let error) = result,
                                                             (error as? CocoaError)?.code != .userCancelled {
                failed = true
            }
        }
        .onChange(of: presenting) { _, now in if !now { payload = nil } }
        .onChange(of: account.sessionID) { _, _ in reset() }
        .onDisappear(perform: reset)
    }

    private func start() {
        failed = false
        saved = false
        task = Task {
            defer { task = nil }
            do {
                let data = try await ClubAPI(server: session.server).athleteDataExport(session: session)
                guard !Task.isCancelled, account.sessionID == sessionID else { return }
                payload = data
                presenting = true
            } catch {
                guard !Task.isCancelled, account.sessionID == sessionID else { return }
                if error as? ClubError == .http(401) { try? account.expire(sessionID) }
                failed = true
            }
        }
    }

    private func reset() {
        task?.cancel()
        task = nil
        payload = nil
        presenting = false
    }
}
