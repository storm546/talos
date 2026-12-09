import CoreTransferable
import PhotosUI
import SwiftUI
import TalosCore
import UIKit
import UniformTypeIdentifiers

@MainActor
struct FoodNutritionLabelView: View {
    private struct ImageWork: Identifiable {
        enum Source {
            case library(PhotosPickerItem)
            case camera(Data)
        }

        let id = UUID()
        let source: Source
    }

    private struct Review: Identifiable {
        let id = UUID()
        let reading: FoodNutritionLabel
    }

    let day: String
    let onUpdate: () -> Void

    @Environment(ClubAccount.self) private var account
    @Environment(\.locale) private var locale
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dismiss) private var dismiss
    @State private var owner: UUID?
    @State private var selectedPhoto: PhotosPickerItem?
    @State private var showingCamera = false
    @State private var capturedPhoto: Data?
    @State private var work: ImageWork?
    @State private var review: Review?
    @State private var failed = false
    @State private var noValues = false

    var body: some View {
        Form {
            if account.session?.user.role == "athlete" {
                Section {
                    Button { showingCamera = true } label: {
                        Label { nutritionLabelText("foodNutritionLabel.camera") } icon: { Image(systemName: "camera") }
                    }
                    PhotosPicker(selection: $selectedPhoto, matching: .images, preferredItemEncoding: .current) {
                        Label { nutritionLabelText("foodNutritionLabel.library") } icon: { Image(systemName: "photo") }
                    }
                } footer: {
                    nutritionLabelText("foodNutritionLabel.privacy")
                }
                .disabled(work != nil)
                Section {
                    if work != nil { ProgressView { nutritionLabelText("foodNutritionLabel.reading") } }
                    if failed { nutritionLabelText("foodNutritionLabel.unreadable").foregroundStyle(.secondary) }
                    if noValues { nutritionLabelText("foodNutritionLabel.empty").foregroundStyle(.secondary) }
                    Button { review = Review(reading: FoodNutritionLabel()) } label: {
                        nutritionLabelText("foodNutritionLabel.manual")
                    }
                    .disabled(work != nil)
                }
            }
        }
        .navigationTitle(nutritionLabelText("foodNutritionLabel.title"))
        .onAppear {
            if owner == nil, account.session?.user.role == "athlete" { owner = account.sessionID }
        }
        .onChange(of: account.sessionID) { _, _ in
            work = nil
            review = nil
            capturedPhoto = nil
            selectedPhoto = nil
            showingCamera = false
            dismiss()
        }
        .onChange(of: selectedPhoto) { _, item in
            if let item, owner == account.sessionID { start(.library(item)) }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background {
                work = nil
                selectedPhoto = nil
                capturedPhoto = nil
                showingCamera = false
            }
        }
        .task(id: work?.id) {
            if let work { await recognize(work) }
        }
        .fullScreenCover(isPresented: $showingCamera, onDismiss: captured) {
            FoodNutritionLabelCamera { photo in
                guard owner == account.sessionID, scenePhase != .background else { return }
                capturedPhoto = photo
                failed = photo == nil
                noValues = false
                showingCamera = false
            }
        }
        .sheet(item: $review) { review in
            if owner == account.sessionID {
                FoodLogView(day: day, entry: .nutritionLabel(review.reading), onUpdate: onUpdate)
            }
        }
    }

    private func captured() {
        let photo = capturedPhoto
        capturedPhoto = nil
        guard let photo, owner == account.sessionID, scenePhase != .background else { return }
        start(.camera(photo))
    }

    private func start(_ source: ImageWork.Source) {
        failed = false
        noValues = false
        work = ImageWork(source: source)
    }

    private func recognize(_ item: ImageWork) async {
        guard !Task.isCancelled, valid(item) else { return }
        defer {
            if work?.id == item.id {
                work = nil
                selectedPhoto = nil
            }
        }
        do {
            let bytes: Data
            switch item.source {
            case .camera(let data): bytes = data
            case .library(let selection):
                guard let photo = try await selection.loadTransferable(type: LabelPhoto.self) else {
                    throw FoodNutritionLabelReader.Failure.unreadable
                }
                bytes = photo.data
            }
            try Task.checkCancellation()
            guard valid(item) else { return }
            let reading = try await FoodNutritionLabelReader.read(bytes,
                prefersBulgarian: locale.language.languageCode?.identifier == "bg")
            guard !Task.isCancelled, valid(item) else { return }
            if reading.hasValues { review = Review(reading: reading) }
            else { noValues = true }
        } catch {
            if !Task.isCancelled, valid(item) { failed = true }
        }
    }

    private func valid(_ item: ImageWork) -> Bool {
        owner == account.sessionID && work?.id == item.id && scenePhase != .background
    }

    private struct LabelPhoto: Transferable {
        let data: Data

        static var transferRepresentation: some TransferRepresentation {
            FileRepresentation(importedContentType: .image) { photo in
                let info = try photo.file.resourceValues(forKeys: [.fileSizeKey])
                guard let size = info.fileSize, size > 0, size <= FoodNutritionLabelReader.maximumImageBytes else {
                    throw FoodNutritionLabelReader.Failure.unreadable
                }
                return LabelPhoto(data: try Data(contentsOf: photo.file))
            }
        }
    }
}

func nutritionLabelText(_ key: LocalizedStringKey) -> Text { Text(key, tableName: "FoodNutritionLabel") }
