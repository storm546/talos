import PhotosUI
import SwiftUI
import TalosCore
import UIKit

@MainActor
struct BodyProgressPhotos: View {
    private struct Photo: Identifiable {
        let url: URL
        let date: Date

        var id: URL { url }
    }

    let session: ClubSession
    let owner: UUID

    @Environment(ClubAccount.self) private var account
    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.scenePhase) private var scenePhase
    @State private var photos: [Photo] = []
    @State private var selected: PhotosPickerItem?
    @State private var camera = false
    @State private var importTask: Task<Void, Never>?
    @State private var deleting: Photo?
    @State private var notice: LocalizedStringKey?

    var body: some View {
        Section {
            if scenePhase == .active, !photos.isEmpty {
                let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout()) : AnyLayout(HStackLayout(alignment: .top))
                layout {
                    if let first = photos.first { preview(first) }
                    if let latest = photos.last, latest.id != photos.first?.id { preview(latest) }
                }
                if photos.count > 2 { bodyMeasurementText("bodyMeasurement.photoCount \(photos.count)") }
            }
            if importTask != nil {
                ProgressView { bodyMeasurementText("bodyMeasurement.savingPhoto") }
            }
            if let notice { bodyMeasurementText(notice).foregroundStyle(.secondary) }

            Button { camera = true } label: { bodyMeasurementText("bodyMeasurement.takePhoto") }
                .disabled(importTask != nil)
            PhotosPicker(selection: $selected, matching: .images, preferredItemEncoding: .current) {
                bodyMeasurementText("bodyMeasurement.choosePhoto")
            }
            .disabled(importTask != nil)
            if let newest = photos.last {
                Button(role: .destructive) { deleting = newest } label: { bodyMeasurementText("bodyMeasurement.deleteLatestPhoto") }
                    .disabled(importTask != nil)
            }
        } header: {
            bodyMeasurementText("bodyMeasurement.progressPhotos")
        } footer: {
            bodyMeasurementText("bodyMeasurement.photoPrivacy")
        }
        .task(id: owner) { reload() }
        .onChange(of: selected) { _, item in
            if let item {
                savePhoto { try await item.loadTransferable(type: LocalPhoto.self)?.data }
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { importTask?.cancel() }
            if phase == .active { reload() }
        }
        .onDisappear {
            if !camera { importTask?.cancel() }
        }
        .fullScreenCover(isPresented: $camera) {
            DevicePhotoCamera(title: bodyMeasurementText("bodyMeasurement.takePhoto"),
                              unavailable: bodyMeasurementText("bodyMeasurement.photoUnavailable"),
                              denied: bodyMeasurementText("bodyMeasurement.photoDenied"),
                              restricted: bodyMeasurementText("bodyMeasurement.photoRestricted"),
                              settings: nutritionLabelText("foodNutritionLabel.settings")) { bytes in
                camera = false
                savePhoto { bytes }
            }
        }
        .alert(bodyMeasurementText("bodyMeasurement.removePhoto"), isPresented: Binding(
            get: { deleting != nil }, set: { if !$0 { deleting = nil } }
        ), presenting: deleting) { photo in
            Button(role: .destructive) { remove(photo) } label: { bodyMeasurementText("bodyMeasurement.remove") }
            Button("common.cancel", role: .cancel) {}
        }
    }

    private func preview(_ photo: Photo) -> some View {
        let date = photo.date.formatted(.dateTime.year().month(.abbreviated).day().locale(locale))
        return VStack(alignment: .leading, spacing: 5) {
            if let image = UIImage(contentsOfFile: photo.url.path) {
                Image(uiImage: image).resizable().scaledToFit().accessibilityHidden(true)
            }
            Text(verbatim: date)
        }
        .frame(maxWidth: .infinity)
        .accessibilityLabel(bodyMeasurementText("bodyMeasurement.photoOf \(date)"))
        .privacySensitive()
    }

    private func directory() throws -> URL {
        let directory = try StrengthWorkoutStore.protectedFile(in: "ProgressPhotos", for: session).deletingPathExtension()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    private func reload() {
        guard account.sessionID == owner else { photos = []; return }
        do {
            let keys: Set<URLResourceKey> = [.creationDateKey, .isRegularFileKey]
            photos = try FileManager.default.contentsOfDirectory(at: directory(), includingPropertiesForKeys: Array(keys),
                                                                  options: .skipsHiddenFiles)
                .filter { $0.pathExtension == "jpg" }
                .compactMap { url in
                    let values = try url.resourceValues(forKeys: keys)
                    guard values.isRegularFile == true, let date = values.creationDate else { return nil }
                    return Photo(url: url, date: date)
                }
                .sorted { ($0.date, $0.url.lastPathComponent) < ($1.date, $1.url.lastPathComponent) }
        } catch {
            notice = "bodyMeasurement.photoReadFailed"
        }
    }

    private func savePhoto(_ load: @escaping @MainActor () async throws -> Data?) {
        guard importTask == nil, account.sessionID == owner else { return }
        notice = nil
        importTask = Task {
            defer { importTask = nil; selected = nil }
            do {
                guard let bytes = try await load() else { throw LocalPhoto.Failure.unreadable }
                try Task.checkCancellation()
                let worker = Task.detached(priority: .userInitiated) { try LocalPhoto.jpegForProgressPhoto(bytes) }
                let jpeg = try await withTaskCancellationHandler { try await worker.value } onCancel: { worker.cancel() }
                guard !Task.isCancelled, account.sessionID == owner else { return }
                let url = try directory().appendingPathComponent(UUID().uuidString).appendingPathExtension("jpg")
                try jpeg.write(to: url, options: [.atomic, .completeFileProtection])
                reload()
            } catch {
                if !Task.isCancelled, account.sessionID == owner { notice = "bodyMeasurement.photoSaveFailed" }
            }
        }
    }

    private func remove(_ photo: Photo) {
        guard account.sessionID == owner, photo.id == photos.last?.id else { return }
        do {
            try FileManager.default.removeItem(at: photo.url)
            notice = nil
            reload()
        } catch {
            notice = "bodyMeasurement.photoRemoveFailed"
        }
    }
}
