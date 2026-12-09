import SwiftUI
import TalosCore

@MainActor
struct ShoppingListView: View {
    private struct Snapshot {
        let sessionID: UUID
        let list: ShoppingList
    }

    @Environment(ClubAccount.self) private var account
    @State private var input = ""
    @State private var snapshot: Snapshot?
    @State private var issue: LocalizedStringKey?

    private var list: ShoppingList? {
        guard snapshot?.sessionID == account.sessionID else { return nil }
        return snapshot?.list
    }

    var body: some View {
        Form {
            if let list {
                Section {
                    TextField(text: $input) { label("shopping.item") }
                        .autocorrectionDisabled()
                        .submitLabel(.done)
                        .onSubmit(addItem)
                        .accessibilityIdentifier("shopping-item-input")
                    Button(action: addItem) { label("shopping.add") }
                        .accessibilityIdentifier("shopping-add")
                    if let issue {
                        label(issue).foregroundStyle(.secondary)
                    }
                } footer: {
                    label(account.session == nil ? "shopping.guest" : "shopping.local")
                }
                Section {
                    if list.items.isEmpty {
                        label("shopping.empty").foregroundStyle(.secondary)
                    }
                    ForEach(list.items) { item in
                        Button {
                            change { $0.setChecked(!item.checked, for: item.id) }
                        } label: {
                            HStack {
                                Image(systemName: item.checked ? "checkmark.circle.fill" : "circle")
                                Text(verbatim: item.name).strikethrough(item.checked)
                                Spacer()
                            }
                            .contentShape(Rectangle())
                        }
                        .accessibilityLabel(Text(verbatim: item.name))
                        .accessibilityAddTraits(item.checked ? .isSelected : [])
                        .accessibilityIdentifier("shopping-item-toggle")
                    }
                    if !list.items.isEmpty {
                        Button(role: .destructive) {
                            change { $0.removeChecked() }
                        } label: { label("shopping.removeChecked") }
                            .disabled(!list.hasCheckedItems)
                            .accessibilityIdentifier("shopping-remove-checked")
                    }
                }
            } else {
                Section {
                    if let issue {
                        label(issue).foregroundStyle(.secondary)
                        Button { restore() } label: { label("shopping.retry") }
                    } else {
                        ProgressView()
                    }
                }
            }
        }
        .navigationTitle(label("shopping.title"))
        .task(id: account.sessionID) {
            input = ""
            restore()
        }
        .onChange(of: input) { _, _ in
            if list != nil { issue = nil }
        }
    }

    private func label(_ key: LocalizedStringKey) -> Text { Text(key, tableName: "Shopping") }

    private func addItem() {
        let text = input
        if change({ try $0.add(text) }) { input = "" }
    }

    private func restore() {
        let sessionID = account.sessionID
        issue = nil
        do {
            snapshot = Snapshot(sessionID: sessionID, list: try store().load(for: account.session))
        } catch {
            snapshot = nil
            issue = "shopping.storageError"
        }
    }

    @discardableResult
    private func change(_ update: (inout ShoppingList) throws -> Void) -> Bool {
        let sessionID = account.sessionID
        guard snapshot?.sessionID == sessionID else { return false }
        do {
            let updated = try store().update(for: account.session, update)
            snapshot = Snapshot(sessionID: sessionID, list: updated)
            issue = nil
            return true
        } catch ShoppingList.AddError.invalidName {
            issue = "shopping.invalidName"
        } catch ShoppingList.AddError.nameTooLong {
            issue = "shopping.nameTooLong \(ShoppingList.nameLimit)"
        } catch ShoppingList.AddError.duplicate {
            issue = "shopping.duplicate"
        } catch ShoppingList.AddError.full {
            issue = "shopping.full \(ShoppingList.itemLimit)"
        } catch {
            issue = "shopping.storageError"
        }
        return false
    }

    private func store() throws -> ShoppingListStore {
        let data = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                              appropriateFor: nil, create: true)
        return ShoppingListStore(directory: data.appendingPathComponent("ShoppingLists", isDirectory: true))
    }
}
