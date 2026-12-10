import SwiftUI
import TalosCore

@MainActor
struct FoodBarcodeView: View {
    private struct Lookup: Equatable {
        let code: String
        let owner: UUID
    }

    private struct Handoff: Identifiable {
        let id = UUID()
        let owner: UUID
        let entry: FoodLogView.Entry
    }

    let day: String
    var onUpdate: () -> Void = {}

    @Environment(ClubAccount.self) private var account
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @FocusState private var editingBarcode: Bool
    @State private var owner: UUID?
    @State private var code = ""
    @State private var lookup: Lookup?
    @State private var notice: LocalizedStringKey?
    @State private var missingCode: String?
    @State private var creating: String?
    @State private var showingCamera = false
    @State private var capturedCode: String?
    @State private var handoff: Handoff?

    var body: some View {
        Group {
            if let creating, let owner {
                BarcodeFoodForm(code: creating, owner: owner) { food in
                    self.creating = nil
                    missingCode = nil
                    notice = nil
                    open(.food(food))
                }
            } else if account.session?.user.role == "athlete" {
                lookupForm
            } else {
                barcodeText("foodBarcode.athleteRequired")
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle(barcodeText(creating == nil ? "foodBarcode.title" : "foodBarcode.create"))
        .toolbar {
            if creating != nil {
                ToolbarItem(placement: .primaryAction) {
                    Button { creating = nil } label: { barcodeText("foodBarcode.backToLookup") }
                }
            }
        }
        .task {
            guard owner == nil, account.session?.user.role == "athlete" else { return }
            owner = account.sessionID
            showingCamera = true
        }
        .task(id: lookup) {
            if let lookup { await search(lookup) }
        }
        .onChange(of: account.sessionID) { _, _ in
            lookup = nil
            showingCamera = false
            capturedCode = nil
            creating = nil
            handoff = nil
            dismiss()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background {
                lookup = nil
                capturedCode = nil
            }
        }
        .fullScreenCover(isPresented: $showingCamera, onDismiss: scanFinished) {
            FoodBarcodeCameraView { digits in
                guard owner == account.sessionID else { return }
                capturedCode = digits
                showingCamera = false
            }
        }
        .sheet(item: $handoff) { selection in
            if selection.owner == account.sessionID {
                FoodLogView(day: day, entry: selection.entry, onUpdate: onUpdate)
            }
        }
    }

    private var digits: String { code.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var lookupForm: some View {
        Form {
            Section {
                TextField(text: Binding(get: { code }, set: editCode)) { barcodeText("foodBarcode.digits") }
                    .keyboardType(.numberPad)
                    .focused($editingBarcode)
                Button(action: beginLookup) { barcodeText("foodBarcode.lookup") }
                    .disabled(digits.isEmpty || lookup != nil)
                if lookup != nil { ProgressView { barcodeText("foodBarcode.searching") } }
                if let notice { barcodeText(notice).foregroundStyle(.secondary) }
            }
            Section {
                Button {
                    editingBarcode = false
                    lookup = nil
                    showingCamera = true
                } label: {
                    Label { barcodeText("foodBarcode.camera") } icon: { Image(systemName: "barcode.viewfinder") }
                }
                if missingCode == digits {
                    Button { creating = digits } label: { barcodeText("foodBarcode.create") }
                }
                Button { open(.quickAdd) } label: { Text("nutrition.quickAdd", tableName: "Nutrition") }
            }
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private func scanFinished() {
        guard let capturedCode, owner == account.sessionID else { return }
        self.capturedCode = nil
        editCode(capturedCode)
        beginLookup()
    }

    private func editCode(_ text: String) {
        code = text
        lookup = nil
        missingCode = nil
        notice = nil
    }

    private func beginLookup() {
        guard let owner, owner == account.sessionID, scenePhase != .background else { return }
        editingBarcode = false
        missingCode = nil
        guard FoodBarcode.isValid(digits) else {
            notice = "foodBarcode.invalid"
            return
        }
        notice = nil
        lookup = Lookup(code: digits, owner: owner)
    }

    private func search(_ request: Lookup) async {
        guard lookup == request, request.owner == account.sessionID, let session = account.session else { return }
        do {
            let food = try await ClubAPI(server: session.server).food(barcode: request.code, session: session)
            guard !Task.isCancelled, lookup == request, request.owner == account.sessionID,
                  scenePhase != .background else { return }
            lookup = nil
            if let food {
                open(.food(food))
            } else {
                notice = "foodBarcode.missing"
                missingCode = request.code
            }
        } catch {
            guard !Task.isCancelled, lookup == request, request.owner == account.sessionID else { return }
            lookup = nil
            switch error as? ClubError {
            case .http(401): try? account.expire(request.owner)
            case .http(403): notice = "foodBarcode.forbidden"
            case .http(422): notice = "foodBarcode.invalid"
            case .http(let code) where code == 429 || (500...599).contains(code): notice = "foodBarcode.offline"
            default: notice = error is URLError ? "foodBarcode.offline" : "foodBarcode.failed"
            }
        }
    }

    private func open(_ entry: FoodLogView.Entry) {
        guard let owner, owner == account.sessionID, scenePhase != .background else { return }
        lookup = nil
        handoff = Handoff(owner: owner, entry: entry)
    }
}

@MainActor
private struct BarcodeFoodForm: View {
    let code: String
    let owner: UUID
    let onCreated: (NutritionDiary.Food) -> Void

    @Environment(ClubAccount.self) private var account
    @Environment(\.scenePhase) private var scenePhase
    @State private var name = ""
    @State private var englishName = ""
    @State private var brand = ""
    @State private var kcal = ""
    @State private var protein = ""
    @State private var carbs = ""
    @State private var fat = ""
    @State private var fibre = ""
    @State private var serving = ""
    @State private var servingGrams = ""
    @State private var adding = false
    @State private var confirming = false
    @State private var draft: FoodBarcode.NewFood?
    @State private var notice: LocalizedStringKey?

    var body: some View {
        Form {
            Section {
                LabeledContent { Text(verbatim: code).monospacedDigit() } label: { barcodeText("foodBarcode.digits") }
                TextField(text: $name) { barcodeText("foodBarcode.name") }
                TextField(text: $englishName) { barcodeText("foodBarcode.englishName") }
                TextField(text: $brand) { barcodeText("foodBarcode.brand") }
            }
            Section {
                number("foodBarcode.kcal", text: $kcal)
                number("foodBarcode.protein", text: $protein)
                number("foodBarcode.carbs", text: $carbs)
                number("foodBarcode.fat", text: $fat)
                number("foodBarcode.fibre", text: $fibre)
            } header: {
                barcodeText("foodBarcode.per100")
            }
            Section {
                TextField(text: $serving) { barcodeText("foodBarcode.servingName") }
                number("foodBarcode.servingGrams", text: $servingGrams)
            } header: {
                barcodeText("foodBarcode.serving")
            }
            Section {
                if adding { ProgressView { barcodeText("foodBarcode.saving") } }
                else { Button(action: prepare) { barcodeText("foodBarcode.savePrivate") } }
                if let notice { barcodeText(notice).foregroundStyle(.secondary) }
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .disabled(adding)
        .alert(barcodeText("foodBarcode.confirm"), isPresented: $confirming) {
            Button { adding = true } label: { barcodeText("foodBarcode.savePrivate") }
            Button("common.cancel", role: .cancel) { draft = nil }
        } message: {
            barcodeText("foodBarcode.confirmNote")
        }
        .task(id: adding) {
            if adding, let draft { await save(draft) }
        }
    }

    private func number(_ key: LocalizedStringKey, text: Binding<String>) -> some View {
        TextField(text: text) { barcodeText(key) }.keyboardType(.decimalPad)
    }

    private func prepare() {
        let portion = nutritionDecimal(servingGrams)
        guard let kcal = nutritionDecimal(kcal), let protein = nutritionDecimal(protein),
              let carbs = nutritionDecimal(carbs), let fat = nutritionDecimal(fat),
              let fibre = nutritionDecimal(fibre, emptyValue: 0),
              servingGrams.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || portion != nil,
              let draft = FoodBarcode.NewFood(barcode: code, name: name, englishName: englishName, brand: brand,
                                               kcal: kcal, protein: protein, carbs: carbs, fat: fat, fibre: fibre,
                                               serving: serving, servingGrams: portion) else {
            notice = "foodBarcode.invalidFood"
            return
        }
        notice = nil
        self.draft = draft
        confirming = true
    }

    private func save(_ draft: FoodBarcode.NewFood) async {
        defer {
            adding = false
            self.draft = nil
        }
        guard owner == account.sessionID, let session = account.session, scenePhase != .background else { return }
        do {
            let food = try await ClubAPI(server: session.server).createBarcodeFood(draft, session: session)
            guard !Task.isCancelled, owner == account.sessionID else { return }
            if scenePhase == .background { notice = "foodBarcode.savedLookup" }
            else { onCreated(food) }
        } catch {
            guard !Task.isCancelled, owner == account.sessionID else { return }
            switch error as? ClubError {
            case .http(401): try? account.expire(owner)
            case .http(403): notice = "foodBarcode.forbidden"
            case .http(409): notice = "foodBarcode.duplicate"
            case .http(422): notice = "foodBarcode.invalidFood"
            default: notice = "foodBarcode.saveFailed"
            }
        }
    }
}

func barcodeText(_ key: LocalizedStringKey) -> Text { Text(key, tableName: "FoodBarcode") }
