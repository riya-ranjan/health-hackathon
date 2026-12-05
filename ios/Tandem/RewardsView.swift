import SwiftUI

/// What the patient has earned, and the cap that bounds it.
///
/// The cap is a legal guardrail (42 CFR 1001.952(hh)), so it is shown rather
/// than hidden, and support is in kind rather than cash.
struct RewardsView: View {
    let patient: Patient
    let payload: Payload

    private var rules: RewardRules { payload.rewardRules }
    private var used: Double { patient.rewardsAwardedUsd }
    private var remaining: Double { max(0, rules.annualCapUsdPerPatient - used) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: CoachTokens.space6) {
                Text("Support")
                    .font(CoachTokens.page)
                    .accessibilityAddTraits(.isHeader)

                VStack(alignment: .leading, spacing: CoachTokens.space3) {
                    SectionLabel(text: "Support this year")
                    CoachCard {
                        VStack(alignment: .leading, spacing: CoachTokens.space3) {
                            PatientDetailRow(key: "Earned", value: "$\(Int(used)) of $\(Int(rules.annualCapUsdPerPatient))")
                            ProgressView(value: used, total: rules.annualCapUsdPerPatient)
                                .tint(CoachTokens.primary)
                                .accessibilityHidden(true)
                            Divider().overlay(CoachTokens.border)
                            PatientDetailRow(key: "Remaining", value: "$\(Int(remaining))")
                        }
                    }
                }

                earned
                costSharing

                VStack(alignment: .leading, spacing: CoachTokens.space3) {
                    SectionLabel(text: "How this works")
                    CoachCard {
                        VStack(alignment: .leading, spacing: CoachTokens.space3) {
                            PatientDetailRow(key: "Form", value: "Items, not cash")
                            PatientDetailRow(key: "Annual cap", value: "$\(Int(rules.annualCapUsdPerPatient))")
                            PatientDetailRow(key: "Tied to", value: "Your care plan")
                            PatientDetailRow(key: "Your choice of doctor", value: "Never a condition")
                        }
                    }
                }
            }
            .padding(CoachTokens.space6)
            .frame(maxWidth: CoachTokens.patientWidth)
            .frame(maxWidth: .infinity)
        }
        .foregroundStyle(CoachTokens.text)
        .background(CoachTokens.canvas.ignoresSafeArea())
    }

    /// What a patient gets back in money, as opposed to in kind.
    private var costSharing: some View {
        let waiver = payload.costSharingWaiver
        return VStack(alignment: .leading, spacing: CoachTokens.space3) {
            SectionLabel(text: "Money back")
            CoachCard {
                VStack(alignment: .leading, spacing: CoachTokens.space3) {
                    Text("Your share of the cost is waived")
                        .font(CoachTokens.patientBodyMedium)
                        .fixedSize(horizontal: false, vertical: true)

                    Divider().overlay(CoachTokens.border)

                    PatientDetailRow(key: "Applies to", value: "Copays and coinsurance")
                    PatientDetailRow(key: "Annual cap",
                                     value: waiver.annualCapUsdPerPatient.map { "$\(Int($0))" } ?? "None")
                    PatientDetailRow(key: "Paid as cash", value: waiver.cashAllowed ? "Yes" : "No")

                    if !patient.costSharingRelief.available,
                       let reason = patient.costSharingRelief.reason {
                        Text(reason)
                            .font(CoachTokens.label)
                            .foregroundStyle(CoachTokens.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    } else {
                        PatientDetailRow(key: "Estimated this year",
                                         value: "$\(Int(patient.costSharingRelief.usd))")
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var earned: some View {
        let offered = patient.actions.compactMap { action -> (String, Double, String)? in
            guard let r = action.reward, r.allowed,
                  let item = r.item, let value = r.valueUsd else { return nil }
            return (item, value, action.measureTitle)
        }
        if !offered.isEmpty {
            VStack(alignment: .leading, spacing: CoachTokens.space3) {
                SectionLabel(text: "Available to you")
                ForEach(Array(offered.enumerated()), id: \.offset) { _, entry in
                    CoachCard {
                        VStack(alignment: .leading, spacing: CoachTokens.space3) {
                            Text(entry.0)
                                .font(CoachTokens.patientBodyMedium)
                                .fixedSize(horizontal: false, vertical: true)
                            Divider().overlay(CoachTokens.border)
                            PatientDetailRow(key: "Value", value: "$\(Int(entry.1))")
                            Button("Request") {}.buttonStyle(CoachButtonStyle(primary: false))
                        }
                    }
                }
            }
        }
    }
}
