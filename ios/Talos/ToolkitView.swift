import SwiftUI
import TalosCore
import UIKit

struct ToolkitView: View {
    private enum Tool: CaseIterable {
        case plates, oneRepMax, warmup

        var title: LocalizedStringKey {
            switch self {
            case .plates: "toolkit.plates"
            case .oneRepMax: "toolkit.oneRepMax"
            case .warmup: "toolkit.warmup"
            }
        }
    }

    private enum Field: Hashable {
        case target, lifted, repetitions, working
    }

    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .body) private var plateButtonWidth = 64.0
    @AppStorage("toolkit.bar") private var bar = 20.0
    @AppStorage("toolkit.plateMask") private var plateMask = 127
    @AppStorage("toolkit.target") private var target = "100"
    @AppStorage("toolkit.lifted") private var lifted = "100"
    @AppStorage("toolkit.reps") private var repetitions = "5"
    @AppStorage("toolkit.working") private var working = "100"
    @FocusState private var field: Field?
    @State private var tool = Tool.plates

    private let signal = Color(red: 1, green: 212.0 / 255, blue: 0)
    private let paper = Color(red: 236.0 / 255, green: 234.0 / 255, blue: 228.0 / 255)
    private let hero = Color(red: 18.0 / 255, green: 19.0 / 255, blue: 21.0 / 255)

    private var available: [Double] {
        StrengthCalculators.plateSizes.enumerated().compactMap { index, plate in
            plateMask & (1 << index) != 0 ? plate : nil
        }
    }

    var body: some View {
        Form {
            Section {
                if typeSize.isAccessibilitySize {
                    toolPicker.pickerStyle(.menu)
                } else {
                    toolPicker.pickerStyle(.segmented)
                }
            }

            switch tool {
            case .plates: plates
            case .oneRepMax: oneRepMax
            case .warmup: warmup
            }
        }
        .navigationTitle(label("toolkit.title"))
        .scrollDismissesKeyboard(.interactively)
        .onChange(of: tool) { field = nil }
        .toolbar {
            if field != nil {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button { field = nil } label: { label("toolkit.done") }
                }
            }
        }
    }

    private var toolPicker: some View {
        Picker(selection: $tool) {
            ForEach(Tool.allCases, id: \.self) { tool in
                label(tool.title).tag(tool)
            }
        } label: {
            label("toolkit.title")
        }
        .accessibilityIdentifier("toolkit-mode")
    }

    @ViewBuilder
    private var barChoice: some View {
        Picker(selection: $bar) {
            ForEach(StrengthCalculators.barSizes, id: \.self) { weight in
                kilograms(weight).tag(weight)
            }
        } label: {
            label("toolkit.bar")
        }
        .accessibilityIdentifier("toolkit-bar")
    }

    @ViewBuilder
    private var plates: some View {
        Section {
            fieldRow("toolkit.target", value: $target, field: .target)
            barChoice
        }

        if let requested = StrengthCalculators.enteredLoad(target),
           let load = StrengthCalculators.plateLoad(target: requested, bar: bar, available: available) {
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    kilograms(load.total)
                        .font(.largeTitle.bold().monospacedDigit())
                        .foregroundStyle(signal)
                        .accessibilityAddTraits(.isHeader)
                    plateSummary(load.plates)
                    sleeve(load.plates)
                    if !load.exact {
                        if requested < bar {
                            label("toolkit.lightest")
                                .foregroundStyle(signal)
                        } else if let above = load.above {
                            label("toolkit.nearest \(number(load.total)) \(number(above))")
                                .foregroundStyle(signal)
                        } else {
                            label("toolkit.nearest \(number(load.total))")
                                .foregroundStyle(signal)
                        }
                    }
                }
                .foregroundStyle(paper)
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(hero, in: RoundedRectangle(cornerRadius: 10))
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
                .accessibilityIdentifier("toolkit-plate-result")
            }
        } else {
            Section { label("toolkit.loadHint").foregroundStyle(.secondary) }
        }

        Section {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: plateButtonWidth), spacing: 8)], spacing: 8) {
                ForEach(Array(StrengthCalculators.plateSizes.enumerated()), id: \.offset) { index, plate in
                    plateToggle(index: index, plate: plate)
                }
            }
        } header: {
            label("toolkit.available")
        } footer: {
            label("toolkit.platesHint")
        }
    }

    private func plateToggle(index: Int, plate: Double) -> some View {
        let mask = 1 << index
        let selected = plateMask & mask != 0
        return Button {
            plateMask ^= mask
        } label: {
            Text(number(plate))
                .font(.body.monospacedDigit())
                .foregroundStyle(selected ? Color.black : Color.primary)
                .frame(maxWidth: .infinity, minHeight: 44)
                .padding(.horizontal, 4)
                .background(selected ? signal : Color.secondary.opacity(0.13), in: RoundedRectangle(cornerRadius: 6))
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(kilograms(plate))
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("toolkit-plate-\(index)")
    }

    private func plateSummary(_ plates: [Double]) -> Text {
        guard !plates.isEmpty else { return label("toolkit.emptyBar") }
        let groups = Dictionary(grouping: plates, by: { $0 })
        let side = groups.keys.sorted(by: >).map { weight in
            let count = groups[weight, default: []].count
            return count > 1 ? "\(number(Double(count))) × \(number(weight))" : number(weight)
        }.joined(separator: " + ")
        return label("toolkit.perSide \(side)")
    }

    private func sleeve(_ plates: [Double]) -> some View {
        Canvas { context, size in
            let shaft = CGRect(x: 0, y: size.height / 2 - 3, width: size.width, height: 6)
            let collar = CGRect(x: 18, y: size.height / 2 - 12, width: 7, height: 24)
            context.fill(Path(shaft), with: .color(paper.opacity(0.55)))
            context.fill(Path(collar), with: .color(paper))

            let stride = max(0, min(14, (size.width - 50) / CGFloat(max(1, plates.count))))
            for (index, plate) in plates.enumerated() {
                let height = size.height * (0.32 + 0.60 * CGFloat(plate / 25))
                let outline = CGRect(x: 28 + CGFloat(index) * stride, y: (size.height - height) / 2,
                                     width: stride * 0.85, height: height)
                context.fill(Path(outline), with: .color(plate >= 20 ? signal : paper))
            }
        }
        .frame(height: 64)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private var oneRepMax: some View {
        Section {
            fieldRow("toolkit.lifted", value: $lifted, field: .lifted)
            fieldRow("toolkit.repetitions", value: $repetitions, field: .repetitions)
        }

        if let load = StrengthCalculators.enteredLoad(lifted),
           let reps = Int(repetitions.trimmingCharacters(in: .whitespacesAndNewlines)), (1...30).contains(reps),
           let brzycki = StrengthCalculators.brzycki(load: load, reps: reps) {
            let epley = StrengthCalculators.epley(load: load, reps: reps)
            let average = (epley + brzycki) / 2
            let reference = number(StrengthCalculators.percentageTableReference(oneRepMax: average))

            Section {
                readout("toolkit.epley", load: epley)
                readout("toolkit.brzycki", load: brzycki)
            } footer: {
                if reps > 10 { label("toolkit.estimateHint") }
            }

            Section {
                ForEach(StrengthCalculators.percentages(oneRepMax: average), id: \.percent) { row in
                    let percent = (Double(row.percent) / 100).formatted(.percent.locale(locale))
                    readout("toolkit.percent \(percent)", load: row.load)
                }
            } header: {
                label("toolkit.reference \(reference)")
            }
        } else {
            Section { label("toolkit.repsHint").foregroundStyle(.secondary) }
        }
    }

    @ViewBuilder
    private var warmup: some View {
        Section {
            fieldRow("toolkit.working", value: $working, field: .working)
            barChoice
        }

        if let load = StrengthCalculators.enteredLoad(working), load > bar {
            Section {
                let sets = StrengthCalculators.warmup(working: load, bar: bar)
                ForEach(Array(sets.enumerated()), id: \.offset) { index, set in
                    VStack(alignment: .leading, spacing: 5) {
                        readout("toolkit.set \(number(Double(index + 1))) \(number(Double(set.reps)))", load: set.load)
                        if let setup = StrengthCalculators.plateLoad(target: set.load, bar: bar, available: available) {
                            if !setup.exact {
                                label("toolkit.nearestBelow \(number(setup.total))")
                            }
                            plateSummary(setup.plates)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                readout("toolkit.workSets", load: load)
            }
        } else {
            Section { label("toolkit.workingHint").foregroundStyle(.secondary) }
        }
    }

    private func fieldRow(_ title: LocalizedStringKey, value: Binding<String>, field identifier: Field) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            label(title).foregroundStyle(.secondary).accessibilityHidden(true)
            TextField(text: value) { label(title) }
                .font(.title3.monospacedDigit())
                .keyboardType(identifier == .repetitions ? .numberPad : .decimalPad)
                .focused($field, equals: identifier)
                .accessibilityIdentifier("toolkit-input-\(identifier)")
        }
    }

    private func readout(_ title: LocalizedStringKey, load: Double) -> some View {
        LabeledContent {
            kilograms(load).monospacedDigit()
        } label: {
            label(title)
        }
    }

    private func number(_ value: Double) -> String {
        value.formatted(.number.grouping(.never).precision(.fractionLength(0...2)).locale(locale))
    }

    private func kilograms(_ value: Double) -> Text {
        label("toolkit.kg \(number(value))")
    }

    private func label(_ key: LocalizedStringKey) -> Text {
        Text(key, tableName: "Toolkit")
    }
}
