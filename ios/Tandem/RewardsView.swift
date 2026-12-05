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
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 5) {
                    Text("Support").font(Theme.serif(27, .semibold)).foregroundStyle(Theme.ink)
                    Text("Earned this year")
                        .font(Theme.label(13, .regular)).foregroundStyle(Theme.muted)
                }

                Panel {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Text("$\(Int(used))").font(Theme.serif(38, .semibold))
                            Text("of $\(Int(rules.annualCapUsdPerPatient))")
                                .font(Theme.serif(17)).foregroundStyle(Theme.muted)
                        }
                        .foregroundStyle(Theme.ink)

                        GeometryReader { geo in
                            HStack(spacing: 0) {
                                Rectangle().fill(Theme.green)
                                    .frame(width: geo.size.width * (used / rules.annualCapUsdPerPatient))
                                Rectangle().fill(Theme.hairline)
                            }
                        }
                        .frame(height: 7)
                        .clipShape(Capsule())

                        DataRow(key: "Remaining", value: "$\(Int(remaining))")
                    }
                }

                earned
                costSharing

                VStack(alignment: .leading, spacing: 10) {
                    SectionLabel(text: "How this works")
                    Panel {
                        VStack(alignment: .leading, spacing: 9) {
                            DataRow(key: "Form", value: "Items, not cash")
                            DataRow(key: "Annual cap", value: "$\(Int(rules.annualCapUsdPerPatient))")
                            DataRow(key: "Tied to", value: "Your care plan")
                            DataRow(key: "Your choice of doctor", value: "Never a condition")
                        }
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 18)
            .padding(.bottom, 32)
        }
        .background(Theme.ground)
    }

    /// What a patient gets back in money, as opposed to in kind.
    private var costSharing: some View {
        let waiver = payload.costSharingWaiver
        return VStack(alignment: .leading, spacing: 10) {
            SectionLabel(text: "Money back")
            Panel {
                VStack(alignment: .leading, spacing: 11) {
                    Text("Your share of the cost is waived")
                        .font(Theme.serif(17, .medium))
                        .foregroundStyle(Theme.ink)
                        .fixedSize(horizontal: false, vertical: true)

                    Divider().overlay(Theme.hairline)

                    DataRow(key: "Applies to", value: "Copays and coinsurance")
                    DataRow(key: "Annual cap",
                            value: waiver.annualCapUsdPerPatient.map { "$\(Int($0))" } ?? "None")
                    DataRow(key: "Paid as cash", value: waiver.cashAllowed ? "Yes" : "No")

                    if !patient.costSharingRelief.available,
                       let reason = patient.costSharingRelief.reason {
                        Text(reason)
                            .font(Theme.label(11, .regular))
                            .foregroundStyle(Theme.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    } else {
                        DataRow(key: "Estimated this year",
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
            VStack(alignment: .leading, spacing: 10) {
                SectionLabel(text: "Available to you")
                ForEach(Array(offered.enumerated()), id: \.offset) { _, entry in
                    Panel {
                        VStack(alignment: .leading, spacing: 11) {
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Text(entry.0)
                                    .font(Theme.serif(16, .medium))
                                    .foregroundStyle(Theme.ink)
                                    .fixedSize(horizontal: false, vertical: true)
                                Spacer(minLength: 6)
                                Text("$\(Int(entry.1))")
                                    .font(Theme.serif(17, .semibold))
                                    .foregroundStyle(Theme.ink)
                            }
                            Button("Request") {}.buttonStyle(SecondaryButtonStyle())
                        }
                    }
                }
            }
        }
    }
}
