import Foundation
import SwiftUI
import TalosCore
import UIKit

@MainActor
struct PersonalWellbeingSection: View {
    let owner: String?
    let onSaved: () -> Void
    @Environment(ClubAccount.self) private var account
    @Environment(\.scenePhase) private var phase
    @State private var journal = PersonalWellbeing()
    @State private var days = PersonalWellbeing.days(at: .now)
    @State private var editing: Edit?
    @State private var loadedID: UUID?
    @State private var issue = false
    @State private var confirmingClear = false
    private struct Edit: Identifiable {
        let day: String
        let id = UUID()
    }

    var body: some View {
        Section {
            if loadedID == account.sessionID, owner == account.session?.owner {
                if let weekly = journal.weeklyEnergy(days: days) {
                    let average = weekly.average.formatted(.number.precision(.fractionLength(1)))
                    Text("well.week \(average) \(weekly.count)", tableName: "PersonalWellbeing")
                }
                if let sample = journal.sleepEnergyPattern(days: days) {
                    let higher = sample.higherMean.formatted(.number.precision(.fractionLength(1)))
                    let lower = sample.lowerMean.formatted(.number.precision(.fractionLength(1)))
                    Text("well.pattern \(higher) \(sample.higher) \(lower) \(sample.lower)", tableName: "PersonalWellbeing")
                }
                if let day = days.first {
                    Button { editing = Edit(day: day) } label: {
                        Text(journal.entry(day) == nil ? "well.checkIn" : "well.editToday", tableName: "PersonalWellbeing")
                    }.accessibilityIdentifier("personal-wellbeing-edit")
                }
                DisclosureGroup {
                    ForEach(Array(days.prefix(7)), id: \.self) { day in
                        Button {
                            editing = Edit(day: day)
                        } label: {
                            HStack {
                                Text(verbatim: day)
                                Spacer()
                                Text(journal.entry(day) == nil ? "well.add" : "well.edit", tableName: "PersonalWellbeing")
                            }
                        }
                    }
                    if days.contains(where: { journal.entry($0) != nil }) {
                        Button(role: .destructive) { confirmingClear = true } label: {
                            Text("well.clear", tableName: "PersonalWellbeing")
                        }
                    }
                } label: { Text("well.history", tableName: "PersonalWellbeing") }
            }
            if issue {
                Text("well.storageIssue", tableName: "PersonalWellbeing")
                Button { reload() } label: { Text("well.retry", tableName: "PersonalWellbeing") }
            }
        } header: { Text("well.title", tableName: "PersonalWellbeing") }
        footer: { Text("well.private", tableName: "PersonalWellbeing") }
        .onChange(of: account.sessionID, initial: true) { _, _ in editing = nil; confirmingClear = false; reload() }
        .onChange(of: phase) { _, phase in if phase == .active { reload() } }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in reload() }
        .sheet(item: $editing) { item in
            WellbeingEditor(day: item.day, rating: journal.entry(item.day)) { rating in
                guard days.prefix(7).contains(item.day) else { return false }
                return update { $0.set(rating, day: item.day, days: days) }
            }
        }
        .confirmationDialog(Text("well.clearConfirm", tableName: "PersonalWellbeing"), isPresented: $confirmingClear) {
            Button(role: .destructive) { _ = update { $0 = PersonalWellbeing() } } label: {
                Text("well.clear", tableName: "PersonalWellbeing")
            }
        }
    }

    private static func file(owner: String?) throws -> URL {
        try StrengthWorkoutStore.protectedFile(in: "PersonalWellbeing", owner: owner.map { "account\n" + $0 } ?? "guest")
    }

    static func read(owner: String?) throws -> PersonalWellbeing {
        do { return try JSONDecoder().decode(PersonalWellbeing.self, from: Data(contentsOf: file(owner: owner))) }
        catch let e as CocoaError where e.code == .fileReadNoSuchFile { return PersonalWellbeing() }
    }

    private func reload() {
        loadedID = nil
        journal = PersonalWellbeing()
        issue = false
        days = PersonalWellbeing.days(at: .now)
        guard owner == account.session?.owner else { return }
        do {
            journal = try Self.read(owner: owner)
            let prior = journal
            journal.trim(to: days)
            if journal != prior { try write(journal) }
            loadedID = account.sessionID
        } catch { issue = true }
    }

    private func write(_ value: PersonalWellbeing) throws {
        try JSONEncoder().encode(value).write(to: Self.file(owner: owner), options: [.atomic, .completeFileProtection])
    }

    private func update(_ change: (inout PersonalWellbeing) -> Void) -> Bool {
        guard owner == account.session?.owner, loadedID == account.sessionID else { return false }
        do {
            var current = try Self.read(owner: owner)
            change(&current)
            try write(current)
            journal = current
            issue = false
            onSaved()
            return true
        } catch { issue = true; return false }
    }
}

private struct WellbeingEditor: View {
    let day: String
    let rating: PersonalWellbeing.Rating?
    let save: (PersonalWellbeing.Rating?) -> Bool
    @Environment(\.dismiss) private var dismiss
    @State private var sleep: Int?
    @State private var energy: Int?
    @State private var issue = false

    init(day: String, rating: PersonalWellbeing.Rating?, save: @escaping (PersonalWellbeing.Rating?) -> Bool) {
        self.day = day
        self.rating = rating
        self.save = save
        _sleep = State(initialValue: rating?.sleep)
        _energy = State(initialValue: rating?.energy)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    field("well.sleep", selection: $sleep)
                    field("well.energy", selection: $energy)
                } footer: { Text("well.scale", tableName: "PersonalWellbeing") }
                if let entry = PersonalWellbeing.Rating(sleep: sleep, energy: energy) {
                    Button { commit(entry) } label: { Text("well.save", tableName: "PersonalWellbeing") }
                }
                if rating != nil {
                    Button(role: .destructive) { commit(nil) } label: { Text("well.remove", tableName: "PersonalWellbeing") }
                }
                if issue { Text("well.storageIssue", tableName: "PersonalWellbeing") }
            }.navigationTitle(day)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("common.cancel") { dismiss() } } }
        }
    }

    private func field(_ key: LocalizedStringKey, selection: Binding<Int?>) -> some View {
        Picker(selection: selection) {
            Text("well.unset", tableName: "PersonalWellbeing").tag(Int?.none)
            ForEach(1...5, id: \.self) { n in Text(verbatim: String(n)).tag(Int?.some(n)) }
        } label: { Text(key, tableName: "PersonalWellbeing") }
    }

    private func commit(_ value: PersonalWellbeing.Rating?) {
        if save(value) { dismiss() } else { issue = true }
    }
}
