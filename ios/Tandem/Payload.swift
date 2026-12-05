import Foundation

/// Decodes the payload built by `tandem payload`.
///
/// Nothing in here computes a measure. Every status, rate and dollar figure was
/// already decided by the deterministic engine in Python; this is a read model.
/// Keys are snake_case on the wire and converted by the decoder.

struct Payload: Decodable {
    let generated: String
    let measurementYear: Int
    let dataSource: DataSource
    let modelBackend: String
    let measures: [String: Measure]
    let performance: [String: Performance]
    let worklist: [WorklistItem]
    let patients: [String: Patient]
    let economics: Economics
    let rewardRules: RewardRules
    let costSharingWaiver: CostSharingWaiver

    /// Measures in a stable display order: outcome measures first.
    var orderedMeasures: [Measure] {
        measures.values.sorted {
            if $0.highPriority != $1.highPriority { return $0.highPriority }
            return $0.id < $1.id
        }
    }
}

struct DataSource: Decodable {
    let name: String
    let url: String
    let note: String
    let patientsTotal: Int
    let patientsAlive: Int
    let adjustments: Adjustments?
}

/// Present only when the synthetic panel was altered to make a measure
/// demoable. Shown in the app rather than kept in a script's comments.
struct Adjustments: Decodable {
    let adjusted: Bool
    let script: String
    let seed: Int
    let what: String
    let why: String
    let patientsAdjusted: Int
    let patientsRemoved: Int
    let note: String
}

struct Programs: Decodable {
    let hedis: String?
    let mips: String?
    let ecqm: String?
    let access: String?

    /// "HEDIS CBP · MIPS Q236 · CMS165" — the guideline being implemented,
    /// which FDA Criterion 4(c) asks us to name in the interface itself.
    var display: String {
        var parts: [String] = []
        if let h = hedis { parts.append("HEDIS \(h)") }
        if let m = mips  { parts.append("MIPS \(m)") }
        if let e = ecqm  { parts.append(e) }
        if let a = access { parts.append("CMS ACCESS \(a)") }
        return parts.joined(separator: " · ")
    }
}

struct Measure: Decodable {
    let id: String
    let title: String
    let shortTitle: String
    let programs: Programs
    let measureType: String
    let highPriority: Bool
    let sources: [String]
    let notes: [String]
    let unverified: [String]

    var typeWord: String {
        measureType == "intermediate_outcome" ? "Outcome measure" : "Process measure"
    }
}

struct Performance: Decodable {
    let measure: String
    let met: Int
    let gap: Int
    let unverifiable: Int
    let excluded: Int
    let notEligible: Int
    let denominator: Int
    let rate: Double
    let rateCeiling: Double

    /// Share of the denominator currently met, 0...1.
    var metFraction: Double {
        denominator > 0 ? Double(met) / Double(denominator) : 0
    }
    var gapFraction: Double {
        denominator > 0 ? Double(gap) / Double(denominator) : 0
    }
    var unverifiableFraction: Double {
        denominator > 0 ? Double(unverifiable) / Double(denominator) : 0
    }

    /// "15 met · 8 open · 1 can't verify · 24 in denominator"
    var breakdown: String {
        var parts = ["\(met) met", "\(gap) open"]
        if unverifiable > 0 { parts.append("\(unverifiable) can't verify") }
        parts.append("\(denominator) in denominator")
        return parts.joined(separator: " · ")
    }
}

struct DraftOrder: Decodable {
    let measure: String
    let measureTitle: String
    let orderText: String
    let satisfies: String
    let sources: [String]
    let requiresClinicianSignoff: Bool
}

struct WorklistItem: Decodable, Identifiable {
    let patientId: String
    let name: String
    let age: Int
    let sex: String
    let topMeasure: String
    let topStatus: String
    let score: Int
    let why: String
    let reason: String
    let value: String?
    let observedOn: String?
    let openCount: Int
    let unverifiableCount: Int
    let route: String?
    let routeLabel: String?
    let routeReason: String?
    let order: DraftOrder?

    var id: String { patientId }

    var demographics: String {
        "\(age) \(sex == "male" ? "M" : sex == "female" ? "F" : "·")"
    }

    /// The short chip: the out-of-range value if there is one, else the action.
    var chip: String {
        if let v = value, !v.isEmpty { return v }
        return topMeasure == "KED" ? "uACR due" : "Action due"
    }
}

struct Reward: Decodable {
    let allowed: Bool
    let item: String?
    let valueUsd: Double?
    let reason: String?
    let remainingCapUsd: Double
    let rulesCitation: String
}

struct PatientAction: Decodable, Identifiable {
    let measure: String
    let measureTitle: String
    let status: String
    let score: Int
    let why: String
    let clinicalReason: String
    let providerAction: String
    let patientText: String
    let patientTextIsModelDraft: Bool
    let patientTextSource: String
    let reward: Reward?
    let sources: [String]
    let fulfillment: FulfillmentPlan?

    var id: String { measure }
}

/// What would happen if the clinician accepts. Every outward step starts
/// awaiting sign-off; the app never shows one as sent.
struct FulfillmentPlan: Decodable {
    let measureId: String
    let summary: String
    let steps: [FulfillmentStep]
    let notes: [String]
}

struct FulfillmentStep: Decodable, Identifiable {
    let kind: String
    let label: String
    let detail: String
    let status: String
    let requiresSignoff: Bool
    let patientVisible: Bool

    var id: String { kind + label }

    var needsApproval: Bool { status == "awaiting_clinician" }

    var statusWord: String {
        switch status {
        case "awaiting_clinician": return "Needs sign-off"
        case "ready_to_send":      return "Ready"
        default:                   return "Blocked"
        }
    }

    var symbol: String {
        switch kind {
        case "lab_order":       return "testtube.2"
        case "virtual_visit":   return "video"
        case "rx_renewal":      return "pills"
        case "device_ship":     return "shippingbox"
        case "patient_message": return "bubble.left"
        default:                return "circle"
        }
    }
}

/// The coded circumstances that decided which procedure suits this patient.
struct PatientContext: Decodable {
    let noTransport: Bool
    let isolated: Bool
    let unstableHousing: Bool
    let advancedCkd: Bool
    let diabetic: Bool
    let onStatin: Bool
    let hasConnectedDevice: Bool
    let sedentaryWork: Bool
    let currentSmoker: Bool
    let drugAllergies: [[String]]
    let reasons: [String]
}

struct MeasureResult: Decodable, Identifiable {
    let patientId: String
    let measureId: String
    let status: String
    let reason: String
    let value: String?
    let observedOn: String?
    let action: String?
    let actionable: Bool
    let detail: MeasureDetail?

    var id: String { measureId }
}

/// The subset of a Gap's `detail` the UI uses. The engine puts far more in
/// there; this decodes only what a clinician sees.
struct MeasureDetail: Decodable {
    let route: String?
    let routeLabel: String?
    let routeReason: String?
    let distanceToTarget: Double?
    let source: String?
}

struct TrendPoint: Decodable, Identifiable {
    let date: String
    let value: Double
    var id: String { date }
}

struct Trends: Decodable {
    let systolic: [TrendPoint]
    let diastolic: [TrendPoint]
    let hba1c: [TrendPoint]
}

struct Patient: Decodable, Identifiable {
    let id: String
    let name: String
    let age: Int
    let sex: String
    let conditions: [String]
    let measures: [MeasureResult]
    let actions: [PatientAction]
    let rewardsAwardedUsd: Double
    let context: PatientContext
    let costSharingRelief: CostSharingRelief
    let trends: Trends

    /// Only the measures this patient is actually in the denominator for.
    var scoredMeasures: [MeasureResult] {
        measures.filter { $0.status != "not_eligible" }
    }
}

struct MeasureValue: Decodable, Identifiable {
    let measure: String
    let available: Bool
    let lowUsd: Double?
    let lowPayer: String?
    let lowSource: String?
    let highUsd: Double?
    let highPayer: String?
    let highSource: String?
    let openGaps: Int
    let lowTotal: Double?
    let highTotal: Double?

    var id: String { measure }
}

struct Economics: Decodable {
    let gapsByMeasure: [String: Int]
    let lowTotalUsd: Double
    let highTotalUsd: Double
    let perMeasure: [MeasureValue]
    let measuresWithoutSchedule: [String]
    let caveats: [String]

    var totalOpenGaps: Int { gapsByMeasure.values.reduce(0, +) }
}

/// Money back to the patient through the one door that is actually open:
/// waiving what they owe, rather than paying them cash.
struct CostSharingWaiver: Decodable {
    let mechanism: String
    let availableUnder: String
    let safeHarbor: String
    let annualCapUsdPerPatient: Double?
    let cashAllowed: Bool
    let appliesTo: String
    let conditions: [String]
    let citation: String
    let caveat: String
}

struct CostSharingRelief: Decodable {
    let available: Bool
    let usd: Double
    let reason: String?
    let basis: String?
    let mechanism: String
    let safeHarbor: String
}

struct RewardRules: Decodable {
    let annualCapUsdPerPatient: Double
    let inKindPreferred: Bool
    let mustTieToOpenGap: Bool
    let mayConditionOnProviderChoice: Bool
    let cashEquivalentsAllowed: Bool
    let citation: String
    let caveat: String
}

// MARK: - Loading

enum PayloadStore {
    /// Decodes the bundled payload. A failure here is a build error, not a
    /// runtime condition worth designing around, so it reports loudly.
    static func load() -> Payload {
        guard let url = Bundle.main.url(forResource: "payload", withExtension: "json") else {
            fatalError("payload.json missing from the app bundle. Run: tandem payload -o ios/Tandem/Resources/payload.json")
        }
        do {
            let data = try Data(contentsOf: url)
            let decoder = JSONDecoder()
            decoder.keyDecodingStrategy = .convertFromSnakeCase
            return try decoder.decode(Payload.self, from: data)
        } catch {
            fatalError("payload.json did not decode: \(error)")
        }
    }
}
