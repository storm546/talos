import PhotosUI
import SwiftUI
import TalosCore

/// Manual kit editor with optional photo detection. Photos only add to the draft; Save is explicit.
@MainActor
struct GymEquipmentView: View {
    let onSaved: () -> Void

    @Environment(ClubAccount.self) private var account
    @Environment(\.scenePhase) private var scenePhase
    @State private var draft: Set<String> = []
    @State private var loadedOwner: String??
    @State private var photos: [Data] = []
    @State private var selection: [PhotosPickerItem] = []
    @State private var camera = false
    @State private var work: Task<Void, Never>?
    @State private var status: LocalizedStringKey?
    @State private var saved = false
    @State private var confirmSend = false

    private var owner: String? { account.session?.owner }
    private var canAnalyse: Bool { account.session?.user.role == "athlete" }
    private var room: Int { GymEquipment.maxPhotos - photos.count }

    var body: some View {
        List {
            if let status { gymText(status).foregroundStyle(.secondary) }
            if work != nil { ProgressView() }
            Section {
                if !photos.isEmpty {
                    gymText("gym.photoCount \(photos.count)")
                    Button(role: .destructive) { photos = [] } label: { gymText("gym.clearPhotos") }
                    Button { analyse(cloud: false) } label: { gymText("gym.readLocal") }
                    if canAnalyse {
                        Button { confirmSend = true } label: { gymText("gym.analyse") }
                    }
                }
                Button { camera = true } label: { gymText("gym.camera") }.disabled(room == 0)
                PhotosPicker(selection: $selection, maxSelectionCount: max(room, 1), matching: .images,
                             preferredItemEncoding: .current) { gymText("gym.library") }
                    .disabled(room == 0)
                if room == 0 { gymText("gym.full").foregroundStyle(.secondary) }
                if !canAnalyse { gymText("gym.signIn").foregroundStyle(.secondary) }
            } header: { gymText("gym.photos") } footer: { gymText("gym.localPrivacy") }
            .disabled(work != nil)
            Section {
                ForEach(GymEquipment.known, id: \.self) { id in
                    Toggle(isOn: Binding(get: { draft.contains(id) }, set: { on in
                        if on { draft.insert(id) } else { draft.remove(id) }
                        saved = false
                    })) { Text(verbatim: exerciseGuideString("equipment.\(id)")) }
                }
            } header: { gymText("gym.manual") }
            Section {
                Button(action: save) { gymText("gym.save") }
                gymText(saved ? "gym.saved" : "gym.unsaved").foregroundStyle(.secondary)
            }
        }
        .navigationTitle(gymText("gym.title"))
        .privacySensitive()
        .confirmationDialog(gymText("gym.sendTitle"), isPresented: $confirmSend, titleVisibility: .visible) {
            Button { analyse(cloud: true) } label: { gymText("gym.sendConfirm") }
            Button(role: .cancel) {} label: { gymText("gym.sendCancel") }
        } message: { gymText("gym.privacy") }
        .onAppear(perform: loadOwner)
        .onChange(of: account.sessionID) { _, _ in
            work?.cancel()
            photos = []
            status = nil
        }
        .onChange(of: owner) { _, _ in
            work?.cancel()
            photos = []
            status = nil
            loadOwner()
        }
        .onChange(of: scenePhase) { _, phase in if phase == .background { work?.cancel(); photos = [] } }
        .onChange(of: selection) { _, items in
            guard !items.isEmpty else { return }
            selection = []
            add(items.prefix(room).map { item in { try await item.loadTransferable(type: LocalPhoto.self)?.data } })
        }
        .fullScreenCover(isPresented: $camera) {
            DevicePhotoCamera(title: gymText("gym.camera"),
                              unavailable: mealPhotoText("mealPhoto.cameraUnavailable"),
                              denied: mealPhotoText("mealPhoto.cameraDenied"),
                              restricted: mealPhotoText("mealPhoto.cameraDenied"),
                              settings: nutritionLabelText("foodNutritionLabel.settings")) { bytes in
                camera = false
                add([{ bytes }])
            }
        }
        .onDisappear { if !camera { work?.cancel() } }
    }

    private func loadOwner() {
        let current = owner
        if let loadedOwner, loadedOwner == current { return }
        loadedOwner = .some(current)
        draft = GymEquipment.saved(owner: current) ?? []
        saved = GymEquipment.saved(owner: current) != nil
    }

    private func add(_ loaders: [@MainActor () async throws -> Data?]) {
        guard work == nil, !loaders.isEmpty else { return }
        let who = owner
        status = nil
        work = Task {
            defer { work = nil }
            var failed = false
            var ready: [Data] = []
            for load in loaders {
                do {
                    guard let bytes = try await load() else { throw LocalPhoto.Failure.unreadable }
                    let worker = Task.detached(priority: .userInitiated) { try LocalPhoto.jpegForMealPhoto(bytes) }
                    ready.append(try await withTaskCancellationHandler { try await worker.value } onCancel: { worker.cancel() })
                } catch { failed = true }
                if Task.isCancelled { return }
            }
            guard who == owner else { return }
            photos = Array((photos + ready).prefix(GymEquipment.maxPhotos))
            if failed { status = "gym.photoFailed" }
        }
    }

    private func analyse(cloud: Bool) {
        let session = account.session
        guard work == nil, !photos.isEmpty, !cloud || session?.user.role == "athlete" else { return }
        let who = owner
        let sid = account.sessionID
        let batch = photos
        status = nil
        work = Task {
            defer { work = nil }
            var found: [[String]] = []
            var failures = 0
            for jpeg in batch {
                do {
                    let labels: [String]
                    if cloud, let session {
                        labels = try await ClubAPI(server: session.server).analyseEquipmentPhoto(jpeg, session: session)
                    } else {
                        labels = try await GymLabelReader.read(jpeg)
                    }
                    guard !Task.isCancelled, who == owner, sid == account.sessionID else { return }
                    found.append(labels)
                } catch {
                    guard !Task.isCancelled, who == owner, sid == account.sessionID else { return }
                    if cloud, error as? ClubError == .http(401) { try? account.expire(sid); return }
                    failures += 1
                }
            }
            guard !Task.isCancelled, who == owner, sid == account.sessionID else { return }
            let before = draft
            draft = GymEquipment.merge(draft: draft, labels: found)
            let added = draft.subtracting(before).count
            if draft != before { saved = false }
            photos = []
            if found.isEmpty { status = cloud ? "gym.failed" : "gym.localFailed" }
            else if failures > 0 { status = "gym.partial \(failures) \(batch.count)" }
            else if added == 0 && found.allSatisfy(\.isEmpty) { status = "gym.none" }
            else { status = "gym.found \(added)" }
        }
    }

    private func save() {
        GymEquipment.save(draft, owner: owner)
        saved = true
        status = nil
        onSaved()
    }
}

func gymText(_ key: LocalizedStringKey) -> Text { Text(key, tableName: "ExerciseGuide") }
