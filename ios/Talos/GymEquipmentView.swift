import PhotosUI
import SwiftUI
import TalosCore

/// Manual kit editor with optional photo detection. Photos only add to the draft; Save is explicit.
@MainActor
struct GymEquipmentView: View {
    var offersLibrary = false

    @Environment(ClubAccount.self) private var account
    @Environment(\.scenePhase) private var scenePhase
    @State private var draft: Set<String> = []
    @State private var loadedSession: UUID?
    @State private var deselected: Set<String> = []
    @State private var sourceSession: UUID?
    @State private var library = false
    @State private var photos: [Data] = []
    @State private var selection: [PhotosPickerItem] = []
    @State private var camera = false
    @State private var work: Task<Void, Never>?
    @State private var status: LocalizedStringKey?
    @State private var saved = false
    @State private var confirmSend = false
    @AccessibilityFocusState private var statusFocused: Bool

    private var owner: String? { account.session?.owner }
    private var canAnalyse: Bool { account.session?.user.role == "athlete" }
    private var room: Int { GymEquipment.maxPhotos - photos.count }

    var body: some View {
        List {
            if let status { gymText(status).foregroundStyle(.secondary).accessibilityFocused($statusFocused) }
            if work != nil { ProgressView() }
            Section {
                if !photos.isEmpty {
                    gymText("gym.photoCount \(photos.count)")
                    HStack {
                        ForEach(Array(photos.enumerated()), id: \.offset) { _, jpeg in
                            GymPhotoThumbnail(jpeg: jpeg)
                        }
                    }.accessibilityHidden(true)
                    Button(role: .destructive, action: clearPhotos) { gymText("gym.clearPhotos") }
                    Button { analyse(cloud: false) } label: { gymText("gym.readLocal") }
                    if canAnalyse {
                        Button { confirmSend = true } label: { gymText("gym.analyse") }
                    }
                }
                Button { sourceSession = account.sessionID; camera = true } label: { gymText("gym.camera") }.disabled(room == 0)
                Button { sourceSession = account.sessionID; library = true } label: { gymText("gym.library") }.disabled(room == 0)
                    .photosPicker(isPresented: $library, selection: $selection, maxSelectionCount: max(room, 1),
                                  matching: .images, preferredItemEncoding: .current)
                if room == 0 { gymText("gym.full").foregroundStyle(.secondary) }
                if !canAnalyse { gymText("gym.signIn").foregroundStyle(.secondary) }
            } header: { gymText("gym.photos") } footer: { gymText("gym.localPrivacy") }
            .disabled(work != nil)
            Section {
                ForEach(GymEquipment.known, id: \.self) { id in
                    Toggle(isOn: Binding(get: { draft.contains(id) }, set: { on in
                        if on {
                            draft.insert(id)
                            deselected.remove(id)
                        } else {
                            draft.remove(id)
                            deselected.insert(id)
                        }
                        saved = false
                    })) { Text(verbatim: exerciseGuideString("equipment.\(id)")) }
                }
            } header: { gymText("gym.manual") }
            Section {
                Button(action: save) { gymText("gym.save") }
                if offersLibrary && saved && ExerciseEquipmentFilters.shared.selection(owner: owner).preset == .mine {
                    NavigationLink { ExerciseGuideLibraryView() } label: { gymText("gym.browseMatches") }
                        .accessibilityIdentifier("gym-browse-matches")
                }
                gymText(saved ? "gym.saved" : "gym.unsaved").foregroundStyle(.secondary)
            }
        }
        .navigationTitle(gymText("gym.title"))
        .privacySensitive()
        .confirmationDialog(gymText("gym.sendTitle"), isPresented: $confirmSend, titleVisibility: .visible) {
            Button { analyse(cloud: true) } label: { gymText("gym.sendConfirm") }
            Button(role: .cancel) {} label: { gymText("gym.sendCancel") }
        } message: { gymText("gym.privacy") }
        .onChange(of: work != nil) { _, working in
            if !working && status != nil { statusFocused = true }
        }
        .onAppear(perform: loadSession)
        .onChange(of: account.sessionID) { _, _ in loadSession() }
        .onChange(of: scenePhase) { _, phase in if phase == .background { clearPhotos() } }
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
        .onDisappear { if !camera && !library { clearPhotos() } }
    }

    private func clearPhotos() {
        work?.cancel()
        photos = []
        selection = []
        sourceSession = nil
        confirmSend = false
        library = false
        camera = false
        status = nil
    }

    private func loadSession() {
        guard loadedSession != account.sessionID else { return }
        clearPhotos()
        loadedSession = account.sessionID
        deselected = []
        let kit = GymEquipment.saved(owner: owner)
        draft = kit ?? []
        saved = kit != nil
    }

    private func add(_ loaders: [@MainActor () async throws -> Data?]) {
        let sid = account.sessionID
        guard work == nil, !loaders.isEmpty, sourceSession == sid else { return }
        sourceSession = nil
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
            guard !Task.isCancelled, sid == account.sessionID else { return }
            photos = Array((photos + ready).prefix(GymEquipment.maxPhotos))
            if failed { status = "gym.photoFailed" }
        }
    }

    private func analyse(cloud: Bool) {
        let session = account.session
        guard work == nil, !photos.isEmpty, !cloud || session?.user.role == "athlete" else { return }
        let sid = account.sessionID
        let batch = photos
        status = nil
        work = Task {
            defer { work = nil }
            do {
                let review = try await GymEquipment.readPhotos(batch) { jpeg in
                    guard sid == account.sessionID else { throw CancellationError() }
                    if cloud, let session {
                        return try await ClubAPI(server: session.server).analyseEquipmentPhoto(jpeg, session: session)
                    }
                    return try await GymLabelReader.read(jpeg)
                }
                guard !Task.isCancelled, sid == account.sessionID else { return }
                let before = draft
                draft = review.applying(to: draft, deselected: deselected)
                if draft != before { saved = false }
                photos = review.remaining
                if photos.count == batch.count { status = cloud ? "gym.failed" : "gym.localFailed" }
                else if !photos.isEmpty { status = "gym.partial \(photos.count) \(batch.count)" }
                else if review.equipment.isEmpty { status = "gym.none" }
                else { status = "gym.found \(draft.subtracting(before).count)" }
            } catch {
                if !Task.isCancelled, sid == account.sessionID, error as? ClubError == .http(401) {
                    try? account.expire(sid)
                }
            }
        }
    }

    private func save() {
        guard loadedSession == account.sessionID else { return }
        ExerciseEquipmentFilters.shared.save(draft, owner: owner)
        saved = true
        status = nil
    }
}

private struct GymPhotoThumbnail: View {
    let jpeg: Data
    @State private var thumbnail: UIImage?

    var body: some View {
        Group {
            if let thumbnail { Image(uiImage: thumbnail).resizable().aspectRatio(contentMode: .fit) }
            else { Color.clear }
        }
        .frame(width: 64, height: 64)
        .onChange(of: jpeg, initial: true) { _, bytes in
            thumbnail = UIImage(data: bytes)?.preparingThumbnail(of: CGSize(width: 128, height: 128))
        }
    }
}

func gymText(_ key: LocalizedStringKey) -> Text { Text(key, tableName: "ExerciseGuide") }
