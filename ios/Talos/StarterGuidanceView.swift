import SwiftUI

public struct StarterPreferences: Codable, Equatable, Sendable {
    public enum AgeBand: String, Codable, CaseIterable, Sendable {
        case unspecified, minor, adult, older
    }

    public var age: AgeBand = .unspecified
    public var movementPlan = false
    public var foodPlan = false
    public var simpleToday = false
    public var topics: Set<StarterTopic> = []
    public var done = false

    public init() {}

    /// Eating-disorder recovery keeps movement untimed and unrecorded.
    public var untrackedMovement: Bool { topics.contains(.eatingDisorder) }
}

/// Raw values are the Android condition keys.
public enum StarterTopic: String, Codable, CaseIterable, Identifiable, Sendable {
    case diabetes
    case foodAllergy = "food_allergy"
    case celiac
    case joints = "joint_pain"
    case pregnancy
    case eatingDisorder = "eating_disorder"
    case pressure = "hypertension"
    case kidney = "chronic_kidney_disease"
    case asthma
    case lactose = "lactose_intolerance"

    public var id: String { rawValue }
}

func starterTopicText(_ topic: StarterTopic) -> Text {
    switch topic {
    case .diabetes: Text("starter.guidance.diabetes", tableName: "StarterGuidance")
    case .foodAllergy: Text("starter.guidance.allergy", tableName: "StarterGuidance")
    case .celiac: Text("starter.guidance.celiac", tableName: "StarterGuidance")
    case .joints: Text("starter.guidance.joints", tableName: "StarterGuidance")
    case .pregnancy: Text("starter.guidance.pregnancy", tableName: "StarterGuidance")
    case .eatingDisorder: Text("starter.guidance.eating", tableName: "StarterGuidance")
    case .pressure: Text("starter.guidance.pressure", tableName: "StarterGuidance")
    case .kidney: Text("starter.guidance.kidney", tableName: "StarterGuidance")
    case .asthma: Text("starter.guidance.asthma", tableName: "StarterGuidance")
    case .lactose: Text("starter.guidance.lactose", tableName: "StarterGuidance")
    }
}

private struct StarterGuidance {
    let words: Text
    let label: Text
    let url: URL
}

private let diabetesSource = URL(string: "https://www.niddk.nih.gov/health-information/diabetes/overview/healthy-living-with-diabetes")!
private let eatingSource = URL(string: "https://www.nimh.nih.gov/health/topics/eating-disorders")!

private func movementGuidance(_ topic: StarterTopic) -> StarterGuidance? {
    switch topic {
    case .diabetes:
        StarterGuidance(words: Text("starter.guidance.diabetes_move", tableName: "StarterGuidance"),
                        label: Text("starter.guidance.link_niddk", tableName: "StarterGuidance"), url: diabetesSource)
    case .joints:
        StarterGuidance(words: Text("starter.guidance.joints_move", tableName: "StarterGuidance"),
                        label: Text("starter.guidance.link_joints", tableName: "StarterGuidance"),
                        url: URL(string: "https://www.nhs.uk/conditions/joint-pain/")!)
    case .pregnancy:
        StarterGuidance(words: Text("starter.guidance.pregnancy_move", tableName: "StarterGuidance"),
                        label: Text("starter.guidance.link_pregnancy_move", tableName: "StarterGuidance"),
                        url: URL(string: "https://www.nhs.uk/pregnancy/keeping-well/exercise/")!)
    case .eatingDisorder:
        StarterGuidance(words: Text("starter.guidance.eating_move", tableName: "StarterGuidance"),
                        label: Text("starter.guidance.link_eating", tableName: "StarterGuidance"), url: eatingSource)
    case .asthma:
        StarterGuidance(words: Text("starter.guidance.asthma_move", tableName: "StarterGuidance"),
                        label: Text("starter.guidance.link_asthma", tableName: "StarterGuidance"),
                        url: URL(string: "https://www.nhs.uk/conditions/asthma/")!)
    default: nil
    }
}

private func foodGuidance(_ topic: StarterTopic) -> StarterGuidance? {
    switch topic {
    case .diabetes:
        StarterGuidance(words: Text("starter.guidance.diabetes_food", tableName: "StarterGuidance"),
                        label: Text("starter.guidance.link_niddk", tableName: "StarterGuidance"), url: diabetesSource)
    case .foodAllergy:
        StarterGuidance(words: Text("starter.guidance.allergy_food", tableName: "StarterGuidance"),
                        label: Text("starter.guidance.link_allergy", tableName: "StarterGuidance"),
                        url: URL(string: "https://www.nhs.uk/conditions/food-allergy/")!)
    case .celiac:
        StarterGuidance(words: Text("starter.guidance.celiac_food", tableName: "StarterGuidance"),
                        label: Text("starter.guidance.link_celiac", tableName: "StarterGuidance"),
                        url: URL(string: "https://www.nhs.uk/conditions/coeliac-disease/treatment/")!)
    case .pregnancy:
        StarterGuidance(words: Text("starter.guidance.pregnancy_food", tableName: "StarterGuidance"),
                        label: Text("starter.guidance.link_pregnancy_food", tableName: "StarterGuidance"),
                        url: URL(string: "https://www.nhs.uk/pregnancy/keeping-well/foods-to-avoid/")!)
    case .eatingDisorder:
        StarterGuidance(words: Text("starter.guidance.eating_food", tableName: "StarterGuidance"),
                        label: Text("starter.guidance.link_eating", tableName: "StarterGuidance"), url: eatingSource)
    case .pressure:
        StarterGuidance(words: Text("starter.guidance.pressure_food", tableName: "StarterGuidance"),
                        label: Text("starter.guidance.link_pressure", tableName: "StarterGuidance"),
                        url: URL(string: "https://www.nhs.uk/live-well/eat-well/food-types/salt-in-your-diet/")!)
    case .kidney:
        StarterGuidance(words: Text("starter.guidance.kidney_food", tableName: "StarterGuidance"),
                        label: Text("starter.guidance.link_kidney", tableName: "StarterGuidance"),
                        url: URL(string: "https://www.niddk.nih.gov/health-information/kidney-disease/chronic-kidney-disease-ckd/healthy-eating-adults-chronic-kidney-disease")!)
    case .lactose:
        StarterGuidance(words: Text("starter.guidance.lactose_food", tableName: "StarterGuidance"),
                        label: Text("starter.guidance.link_lactose", tableName: "StarterGuidance"),
                        url: URL(string: "https://www.niddk.nih.gov/health-information/digestive-diseases/lactose-intolerance/eating-diet-nutrition")!)
    default: nil
    }
}

/// Bundled guidance for the chosen topics. A source opens only when the person taps its link.
struct StarterGuidanceView: View {
    let topics: Set<StarterTopic>
    let movement: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(StarterTopic.allCases.filter(topics.contains)) { topic in
                if let entry = movement ? movementGuidance(topic) : foodGuidance(topic) {
                    VStack(alignment: .leading, spacing: 8) {
                        starterTopicText(topic).font(.headline)
                        entry.words
                        Link(destination: entry.url) { entry.label }
                            .accessibilityIdentifier("starter-condition-source-\(topic.rawValue)")
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("starter-condition-\(movement ? "movement" : "food")-\(topic.rawValue)")
                }
            }
        }
    }
}
