@preconcurrency import CoreLocation
import PhotosUI
import SwiftUI
import TalosCore
import UIKit

@MainActor
struct CookingView: View {
    private struct ToLog: Identifiable {
        let recipe: NutritionRecipe
        var id: Int { recipe.id }
    }

    let day: String

    @Environment(ClubAccount.self) private var account
    @Environment(\.locale) private var locale
    @Environment(\.scenePhase) private var scenePhase
    @State private var ingredients: [String] = []
    @State private var ingredient = ""
    @State private var goal = PantryCooking.Goal.highProtein
    @State private var ideas: [PantryCooking.Idea]?
    @State private var saved: [Int: NutritionRecipe] = [:]
    @State private var nearby: PantryCooking.NearbyStores?
    @State private var selection: PhotosPickerItem?
    @State private var photo: Data?
    @State private var camera = false
    @State private var logging: ToLog?
    @State private var work: Task<Void, Never>?
    @State private var issue: LocalizedStringKey?
    @State private var location = PantryLocation()
    @State private var findingLocation = false

    private var language: String { locale.language.languageCode?.identifier ?? "en" }
    private var busy: Bool { work != nil || findingLocation }

    var body: some View {
        List {
            if let issue { cookingText(issue).foregroundStyle(.secondary) }
            if busy { ProgressView() }
            Group {
                ingredientSection
                photoSection
                storesSection
                options
                results
            }
            .disabled(busy)
        }
        .navigationTitle(cookingText("cook.title"))
        .privacySensitive()
        .onChange(of: selection) { _, item in
            if let item { preparePhoto { try await item.loadTransferable(type: LocalPhoto.self)?.data } }
        }
        .onChange(of: goal) { _, _ in clearIdeas() }
        .onChange(of: account.sessionID) { _, _ in
            cancel()
            ingredients = []
            ingredient = ""
            nearby = nil
            clearIdeas()
            logging = nil
        }
        .onChange(of: scenePhase) { _, phase in if phase == .background { cancel() } }
        .onDisappear { if !camera { cancel() } }
        .fullScreenCover(isPresented: $camera) {
            DevicePhotoCamera(title: cookingText("cook.photo"),
                              unavailable: mealPhotoText("mealPhoto.cameraUnavailable"),
                              denied: mealPhotoText("mealPhoto.cameraDenied"),
                              restricted: mealPhotoText("mealPhoto.cameraDenied"),
                              settings: nutritionLabelText("foodNutritionLabel.settings")) { bytes in
                camera = false
                preparePhoto { bytes }
            }
        }
        .sheet(item: $logging) { item in
            FoodLogView(day: day, entry: .food(item.recipe.food), onUpdate: {})
        }
    }

    private var ingredientSection: some View {
        Section {
            if ingredients.isEmpty { cookingText("cook.emptyPantry").foregroundStyle(.secondary) }
            ForEach(ingredients, id: \.self) { Text(verbatim: $0) }
                .onDelete { ingredients.remove(atOffsets: $0); clearIdeas() }
            TextField(text: $ingredient) { cookingText("cook.ingredient") }
                .onSubmit(addTypedIngredient)
            Button(action: addTypedIngredient) { cookingText("cook.add") }
                .disabled(ingredients.count >= 30 || ingredient.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        } header: { cookingText("cook.ingredients") }
    }

    private var photoSection: some View {
        Section {
            if let photo, let image = UIImage(data: photo) {
                Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 200)
                    .accessibilityLabel(cookingText("cook.preview"))
                Button { analyse(photo) } label: { cookingText("cook.analyse") }
            }
            Button { camera = true } label: { cookingText("cook.photo") }
            PhotosPicker(selection: $selection, matching: .images, preferredItemEncoding: .current) {
                cookingText("cook.library")
            }
        } header: { cookingText("cook.pantry") }
          footer: { cookingText("cook.photoPrivacy") }
    }

    private var storesSection: some View {
        Section {
            Button(action: findStores) { cookingText("cook.findStores") }
            if let nearby {
                if nearby.stores.isEmpty { cookingText("cook.noStores") }
                ForEach(Array(nearby.stores.prefix(6).enumerated()), id: \.offset) { _, store in
                    let distance = (store.distanceM / 1_000).formatted(.number.precision(.fractionLength(1)).locale(locale))
                    LabeledContent {
                        cookingText("cook.distance \(distance)")
                    } label: { Text(verbatim: store.name) }
                }
                Text(verbatim: nearby.attribution).font(.footnote).foregroundStyle(.secondary)
                Button { self.nearby = nil; clearIdeas() } label: { cookingText("cook.clearStores") }
            }
        } footer: { cookingText("cook.storePrivacy") }
    }

    private var options: some View {
        Section {
            Picker(selection: $goal) {
                ForEach(PantryCooking.Goal.allCases) { goal in
                    cookingText(LocalizedStringKey("cook.goal." + goal.rawValue)).tag(goal)
                }
            } label: { cookingText("cook.goal") }
            Button(action: suggest) { cookingText("cook.suggest") }.disabled(ingredients.isEmpty)
        }
    }

    @ViewBuilder private var results: some View {
        if let ideas {
            if ideas.isEmpty { cookingText("cook.noIdeas") }
            ForEach(Array(ideas.enumerated()), id: \.offset) { index, idea in
                Section {
                    if let minutes = idea.minutes { cookingText("cook.minutes \(minutes)") }
                    let kcal = idea.perServing.kcal.formatted(.number.precision(.fractionLength(0...1)).locale(locale))
                    cookingText("cook.energy \(kcal)")
                    if !idea.nutritionComplete { cookingText("cook.incomplete") }
                    if !idea.missing.isEmpty { cookingText("cook.missing \(idea.missing.joined(separator: ", "))") }
                    if let stores = idea.storesLine { Text(verbatim: stores) }
                    ForEach(Array(idea.steps.enumerated()), id: \.offset) { step, text in
                        cookingText("cook.step \(step + 1) \(text)")
                    }
                    if saved[index] == nil {
                        Button { save(idea, index: index, log: false) } label: { cookingText("cook.save") }
                            .disabled(idea.recipeDraft == nil)
                    }
                    Button { save(idea, index: index, log: true) } label: { cookingText("cook.log") }
                        .disabled(idea.recipeDraft == nil)
                } header: {
                    Text(verbatim: idea.name)
                }
            }
        }
    }

    private func addTypedIngredient() {
        let names = ingredient.split(separator: ",").map(String.init)
        guard names.allSatisfy({ $0.trimmingCharacters(in: .whitespacesAndNewlines).unicodeScalars.count <= 60 }) else {
            issue = "cook.invalidIngredient"
            return
        }
        ingredient = ""
        issue = nil
        addIngredients(names)
    }

    private func addIngredients(_ names: [String]) {
        var seen = Set(ingredients.map { $0.lowercased() })
        for raw in names {
            let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard (1...60).contains(name.unicodeScalars.count), ingredients.count < 30,
                  seen.insert(name.lowercased()).inserted else { continue }
            ingredients.append(name)
        }
        clearIdeas()
    }

    private func preparePhoto(_ load: @escaping @MainActor () async throws -> Data?) {
        guard !busy else { return }
        let owner = account.sessionID
        issue = nil
        photo = nil
        work = Task {
            defer { work = nil; selection = nil }
            do {
                guard let bytes = try await load() else { throw LocalPhoto.Failure.unreadable }
                try Task.checkCancellation()
                let worker = Task.detached(priority: .userInitiated) { try LocalPhoto.jpegForMealPhoto(bytes) }
                let prepared = try await withTaskCancellationHandler { try await worker.value } onCancel: { worker.cancel() }
                guard owner == account.sessionID, !Task.isCancelled, scenePhase != .background else { return }
                photo = prepared
            } catch {
                if owner == account.sessionID, !Task.isCancelled { issue = "cook.photoFailed" }
            }
        }
    }

    private func analyse(_ bytes: Data) {
        execute(error: "cook.photoFailed", forbidden: "cook.modelRestricted", request: { api, session in
            try await api.analysePantryPhoto(bytes, session: session)
        }) { items in
            photo = nil
            if items.isEmpty { issue = "cook.photoEmpty" }
            else { addIngredients(items.map { $0.name(language: language) }) }
        }
    }

    private func suggest() {
        let names = ingredients
        let target = goal
        let stores = nearby?.stores ?? []
        execute(error: "cook.suggestFailed", forbidden: "cook.modelRestricted", request: { api, session in
            try await api.cookingIdeas(ingredients: names, goal: target, language: language, stores: stores, session: session)
        }) { result in
            clearIdeas()
            ideas = result
        }
    }

    private func save(_ idea: PantryCooking.Idea, index: Int, log: Bool) {
        if let recipe = saved[index], log {
            logging = ToLog(recipe: recipe)
            return
        }
        guard let draft = idea.recipeDraft else { return }
        execute(error: "cook.saveFailed", request: { api, session in
            try await api.saveNutritionRecipe(draft, editing: nil, session: session)
        }) { recipe in
            saved[index] = recipe
            if log { logging = ToLog(recipe: recipe) }
        }
    }

    private func findStores() {
        guard !busy, account.session?.user.role == "athlete" else { return }
        issue = nil
        findingLocation = true
        let owner = account.sessionID
        location.request { coordinates in
            findingLocation = false
            guard account.sessionID == owner else { return }
            guard let (latitude, longitude) = coordinates else { issue = "cook.locationUnavailable"; return }
            execute(error: "cook.storesFailed", request: { api, session in
                try await api.pantryStores(latitude: latitude, longitude: longitude, session: session)
            }) { stores in
                nearby = stores
                clearIdeas()
            }
        }
    }

    private func execute<Value: Sendable>(error message: LocalizedStringKey,
                                          forbidden: LocalizedStringKey? = nil,
                                          request: @escaping (ClubAPI, ClubSession) async throws -> Value,
                                          apply: @escaping (Value) -> Void) {
        guard !busy, let session = account.session, session.user.role == "athlete" else { return }
        let owner = account.sessionID
        issue = nil
        work = Task {
            defer { work = nil }
            do {
                let value = try await request(ClubAPI(server: session.server), session)
                guard !Task.isCancelled, account.sessionID == owner, scenePhase != .background else { return }
                apply(value)
            } catch {
                guard !Task.isCancelled, account.sessionID == owner else { return }
                if error as? ClubError == .http(401) { try? account.expire(owner) }
                else if error as? ClubError == .http(403), let forbidden { issue = forbidden }
                else { issue = message }
            }
        }
    }

    private func clearIdeas() { ideas = nil; saved = [:] }

    private func cancel() {
        work?.cancel()
        location.cancel()
        findingLocation = false
        photo = nil
        selection = nil
    }
}

@MainActor
private final class PantryLocation: NSObject, CLLocationManagerDelegate {
    private var manager: CLLocationManager?
    private var completion: (((Double, Double)?) -> Void)?
    private var requestedLocation = false

    func request(_ completion: @escaping ((Double, Double)?) -> Void) {
        cancel()
        let manager = CLLocationManager()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
        self.manager = manager
        self.completion = completion
        next(ObjectIdentifier(manager))
    }

    func cancel() {
        manager?.stopUpdatingLocation()
        manager?.delegate = nil
        manager = nil
        requestedLocation = false
        completion = nil
    }

    private func next(_ id: ObjectIdentifier) {
        guard let manager, ObjectIdentifier(manager) == id, completion != nil, !requestedLocation else { return }
        switch manager.authorizationStatus {
        case .notDetermined: manager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse, .authorizedAlways:
            requestedLocation = true
            manager.requestLocation()
        case .denied, .restricted: finish(nil, for: id)
        @unknown default: finish(nil, for: id)
        }
    }

    private func finish(_ coordinates: (Double, Double)?, for id: ObjectIdentifier) {
        guard let manager, ObjectIdentifier(manager) == id else { return }
        let callback = completion
        cancel()
        callback?(coordinates)
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let id = ObjectIdentifier(manager)
        Task { @MainActor [weak self] in self?.next(id) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let coordinate = locations.last(where: { $0.horizontalAccuracy >= 0 })?.coordinate
        let position = coordinate.map { ($0.latitude, $0.longitude) }
        let id = ObjectIdentifier(manager)
        Task { @MainActor [weak self] in self?.finish(position, for: id) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: any Error) {
        let id = ObjectIdentifier(manager)
        Task { @MainActor [weak self] in self?.finish(nil, for: id) }
    }
}

func cookingText(_ key: LocalizedStringKey) -> Text { Text(key, tableName: "Cooking") }
