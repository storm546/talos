import SwiftUI
import TalosCore

/// Front/back body figure on Today. Regions are filled by training exposure; selecting one lists the
/// muscles behind it with direct and assisting counts and the exercises that trained them.
struct TodayMuscleFigureView: View {
    let figure: TodayMuscleFigure
    let nutrition: TodaySummary.Nutrition?
    /// Hidden Today cards must not leak through the figure: training drives the diagram, nutrition the bars,
    /// and a hidden body card stops the automatic body type from reading the athlete's sex.
    var showsTraining = true
    var showsBody = true

    @AppStorage("today.figure.back") private var back = false
    @AppStorage("today.figure.body") private var bodyType = "auto"
    @State private var selected: String?
    @Environment(\.locale) private var locale
    @Environment(\.colorScheme) private var colorScheme

    private var female: Bool { bodyType == "female" || (bodyType == "auto" && showsBody && figure.sex == "female") }
    private var geometry: BodyFigureGeometry? { BodyFigureGeometry.load(female: female, back: back) }
    private let accent = Color(red: 1, green: 0.83, blue: 0)

    private func text(_ key: String, fallback: String) -> String {
        String(localized: String.LocalizationValue(key), table: "TodayMuscleFigure", locale: locale)
            .replacingOccurrences(of: key, with: fallback)
    }

    private func regionName(_ slug: String) -> String {
        text("figure.region.\(slug)", fallback: slug.replacingOccurrences(of: "_", with: " ").capitalized)
    }

    /// Muscle names come from the exercise guide so both screens say the same thing.
    private func muscleName(_ id: String) -> String { exerciseGuideString("muscle.\(id)") }

    /// Regions the figure can select; the geometry also carries decorative parts (hair, head, hands, feet...).
    private static let selectable: Set<String> = [
        "chest", "deltoids", "trapezius", "upper-back", "lower-back", "biceps", "triceps", "forearm",
        "abs", "obliques", "gluteal", "quadriceps", "hamstring", "adductors", "calves", "neck",
    ]

    private func selectableRegions(_ geometry: BodyFigureGeometry) -> [String] {
        geometry.regions.map(\.slug).filter(Self.selectable.contains)
    }

    private func levelName(_ level: Int) -> String {
        level <= 0 ? text("figure.level.none", fallback: "none") : text("figure.level.\(min(level, 4))", fallback: "\(level)")
    }

    private func fill(_ level: Int) -> Color {
        let step = Double(min(max(level, 0), 4))
        return step == 0 ? Color.secondary.opacity(0.12) : accent.opacity(0.25 + 0.18 * step)
    }

    var body: some View {
        if showsTraining { full } else { progress }
    }

    private var full: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("figure.title", tableName: "TodayMuscleFigure")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            HStack {
                Picker(selection: $back) {
                    Text("figure.front", tableName: "TodayMuscleFigure").tag(false)
                    Text("figure.back", tableName: "TodayMuscleFigure").tag(true)
                } label: { Text("figure.view", tableName: "TodayMuscleFigure") }
                .pickerStyle(.segmented)
                Picker(selection: $bodyType) {
                    Text("figure.auto", tableName: "TodayMuscleFigure").tag("auto")
                    Text("figure.male", tableName: "TodayMuscleFigure").tag("male")
                    Text("figure.female", tableName: "TodayMuscleFigure").tag("female")
                } label: { Text("figure.body", tableName: "TodayMuscleFigure") }
                .pickerStyle(.menu)
            }
            if let geometry {
                diagram(geometry)
                    .frame(height: 360)
                    .frame(maxWidth: .infinity)
                legend
                regionButtons(geometry)
                if let selected { detail(selected) }
            } else {
                Text("figure.unavailable", tableName: "TodayMuscleFigure")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            progress
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 16))
        .onChange(of: back) { _, _ in selected = nil }
    }

    private func diagram(_ geometry: BodyFigureGeometry) -> some View {
        GeometryReader { proxy in
            let bounds = geometry.bounds
            let scale = min(proxy.size.width / max(bounds.width, 1), proxy.size.height / max(bounds.height, 1))
            let transform = CGAffineTransform(translationX: -bounds.minX, y: -bounds.minY)
                .concatenating(CGAffineTransform(scaleX: scale, y: scale))
                .concatenating(CGAffineTransform(translationX: (proxy.size.width - bounds.width * scale) / 2,
                                                 y: (proxy.size.height - bounds.height * scale) / 2))
            ZStack {
                ForEach(geometry.regions, id: \.slug) { region in
                    let path = region.path.applying(transform)
                    let level = figure.level(region: region.slug, back: back)
                    path.fill(fill(level))
                    path.stroke(selected == region.slug ? accent : Color.secondary.opacity(0.5),
                                lineWidth: selected == region.slug ? 2.5 : 0.75)
                }
                if let outline = geometry.outline {
                    outline.applying(transform).stroke(Color.secondary, lineWidth: 1)
                }
            }
            .contentShape(Rectangle())
            .gesture(SpatialTapGesture().onEnded { tap in
                let hit = geometry.regions.last { Self.selectable.contains($0.slug) && $0.path.applying(transform).contains(tap.location) }?.slug
                selected = hit == selected ? nil : hit
            })
        }
        .accessibilityHidden(true)
    }

    /// Visible native buttons, one per selectable region: the route for VoiceOver, Switch Control and keyboards.
    private func regionButtons(_ geometry: BodyFigureGeometry) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), spacing: 6)], alignment: .leading, spacing: 6) {
            ForEach(selectableRegions(geometry), id: \.self) { slug in
                Button { selected = selected == slug ? nil : slug } label: {
                    Text(verbatim: regionName(slug)).font(.footnote).frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .tint(selected == slug ? accent : .secondary)
                .accessibilityValue(Text(verbatim: levelName(figure.level(region: slug, back: back))))
                .accessibilityAddTraits(selected == slug ? .isSelected : [])
            }
        }
    }

    private var legend: some View {
        HStack(spacing: 6) {
            Text("figure.low", tableName: "TodayMuscleFigure").font(.caption)
            ForEach(0..<5) { level in
                RoundedRectangle(cornerRadius: 3).fill(fill(level)).frame(width: 22, height: 10)
            }
            Text("figure.high", tableName: "TodayMuscleFigure").font(.caption)
        }
        .foregroundStyle(.secondary)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("figure.legend", tableName: "TodayMuscleFigure"))
    }

    @ViewBuilder
    private func detail(_ slug: String) -> some View {
        let muscles = figure.muscles(region: slug, back: back)
        VStack(alignment: .leading, spacing: 8) {
            Text(verbatim: regionName(slug)).font(.subheadline.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
            if muscles.isEmpty {
                Text("figure.noMuscles", tableName: "TodayMuscleFigure").font(.footnote).foregroundStyle(.secondary)
            }
            ForEach(muscles) { muscle in
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: muscleName(muscle.id)).font(.body)
                    Text("figure.counts \(muscle.direct) \(muscle.assisting)", tableName: "TodayMuscleFigure")
                        .font(.footnote).foregroundStyle(.secondary)
                    if !muscle.exercises.isEmpty {
                        Text(verbatim: muscle.exercises.map { locale.language.languageCode?.identifier == "en"
                                ? ($0.nameEn ?? $0.name) : $0.name }.joined(separator: ", "))
                            .font(.footnote)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
        .monospacedDigit()
    }

    /// Calories and protein against the plan, from the Today snapshot already loaded.
    @ViewBuilder
    private var progress: some View {
        if let nutrition, nutrition.logs > 0 {
            VStack(alignment: .leading, spacing: 8) {
                if let eaten = nutrition.eaten.kcal, let goal = nutrition.target?.kcal, goal > 0 {
                    bar("figure.calories", eaten, goal)
                }
                if let eaten = nutrition.eaten.proteinG, let goal = nutrition.target?.proteinG, goal > 0 {
                    bar("figure.protein", eaten, goal)
                }
            }
        }
    }

    private func bar(_ title: LocalizedStringKey, _ value: Double, _ goal: Double) -> some View {
        let shown = value.formatted(.number.precision(.fractionLength(0)).locale(locale))
        let target = goal.formatted(.number.precision(.fractionLength(0)).locale(locale))
        return VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(title, tableName: "TodayMuscleFigure")
                Spacer()
                Text(verbatim: "\(shown) / \(target)").monospacedDigit()
            }
            .font(.footnote)
            ProgressView(value: min(max(value, 0), goal), total: goal).tint(accent)
        }
        .accessibilityElement(children: .combine)
    }
}
