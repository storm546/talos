import Foundation

public struct ShoppingList: Codable, Equatable, Sendable {
    public struct Item: Codable, Equatable, Identifiable, Sendable {
        public let name: String
        public fileprivate(set) var checked = false
        public var id: String { name }
    }

    public enum AddError: Error, Equatable {
        case invalidName, nameTooLong, duplicate, full
    }

    public static let nameLimit = 80
    public static let itemLimit = 60

    public private(set) var items: [Item] = []
    public var hasCheckedItems: Bool { items.contains(where: \.checked) }

    public init() {}

    public mutating func add(_ input: String) throws {
        let name = input.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !name.isEmpty, !name.unicodeScalars.contains(where: Self.isControl) else {
            throw AddError.invalidName
        }
        guard name.utf16.count <= Self.nameLimit else { throw AddError.nameTooLong }
        guard !items.contains(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) else {
            throw AddError.duplicate
        }
        guard items.count < Self.itemLimit else { throw AddError.full }
        items.append(Item(name: name))
        items.sort { $0.name.caseInsensitiveCompare($1.name) == .orderedAscending }
    }

    public mutating func setChecked(_ checked: Bool, for id: Item.ID) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        items[index].checked = checked
    }

    public mutating func removeChecked() {
        items.removeAll(where: \.checked)
    }

    private static func isControl(_ scalar: Unicode.Scalar) -> Bool {
        scalar.value < 0x20 || (0x7f...0x9f).contains(scalar.value)
    }
}

/// Read the latest state before each mutation. Call the store from one actor, including across windows.
public struct ShoppingListStore {
    private let directory: URL
    private var file: URL { directory.appendingPathComponent("lists.json") }

    public init(directory: URL) {
        self.directory = directory
    }

    public func load(for session: ClubSession?) throws -> ShoppingList {
        try lists()[scope(for: session)] ?? ShoppingList()
    }

    @discardableResult
    public func update(for session: ClubSession?, _ change: (inout ShoppingList) throws -> Void) throws -> ShoppingList {
        let key = try scope(for: session)
        var saved = try lists()
        var list = saved[key] ?? ShoppingList()
        try change(&list)
        saved[key] = list.items.isEmpty ? nil : list
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(saved)
        #if os(iOS)
        var localDirectory = directory
        var attributes = URLResourceValues()
        attributes.isExcludedFromBackup = true
        try localDirectory.setResourceValues(attributes)
        try data.write(to: file, options: [.atomic, .completeFileProtection])
        #else
        try data.write(to: file, options: .atomic)
        #endif
        return list
    }

    private func scope(for session: ClubSession?) throws -> String {
        guard let session else { return "guest" }
        guard session.user.id > 0 else { throw ClubError.invalidResponse }
        return session.owner
    }

    private func lists() throws -> [String: ShoppingList] {
        do {
            return try JSONDecoder().decode([String: ShoppingList].self, from: Data(contentsOf: file))
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return [:]
        }
    }
}
