import SwiftUI

/// One patient: their measure statuses, the readings behind them, and a draft
/// order per open gap.
///
/// Everything asserting a status comes from the engine and names its measure.
/// The order text is labelled a draft and requires sign-off.
struct ProviderPatientView: View {
    let patient: Patient
    let item: WorklistItem
    let payload: Payload

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                header
                statuses
                readings
                ForEach(patient.actions) { action in
                    draftOrder(action)
                }
                conditions
            }
            .padding(.horizontal, 20)
            .padding(.top, 10)
            .padding(.bottom, 32)
        }
        .background(Theme.ground)
        // The serif header carries the name; repeating it in the bar is noise.
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(patient.name).font(Theme.serif(25, .semibold)).foregroundStyle(Theme.ink)
            Text("\(patient.age) · \(patient.sex.capitalized)")
                .font(Theme.label(13, .regular)).foregroundStyle(Theme.muted)
        }
    }

    private var statuses: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel(text: "Measure status")
            ForEach(patient.scoredMeasures) { result in
                let measure = payload.measures[result.measureId]
                Panel {
                    VStack(alignment: .leading, spacing: 9) {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(measure?.shortTitle ?? result.measureId)
                                .font(Theme.serif(16, .medium)).foregroundStyle(Theme.ink)
                            Spacer(minLength: 6)
                            Text(Theme.word(for: result.status))
                                .font(Theme.label(11, .semibold))
                                .foregroundStyle(Theme.card)
                                .padding(.horizontal, 8).padding(.vertical, 3)
                                .background(Theme.tint(for: result.status))
                                .clipShape(Capsule())
                        }

                        if let value = result.value, let on = result.observedOn {
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Text(value)
                                    .font(Theme.serif(28, .semibold))
                                    .foregroundStyle(Theme.tint(for: result.status))
                                Text(on)
                                    .font(Theme.label(12, .regular))
                                    .foregroundStyle(Theme.muted)
                            }
                        }

                        Text(result.reason)
                            .font(Theme.label(12, .regular))
                            .foregroundStyle(Theme.muted)
                            .fixedSize(horizontal: false, vertical: true)

                        if let measure {
                            Divider().overlay(Theme.hairline)
                            DataRow(key: "Measure", value: measure.programs.display)
                            DataRow(key: "Type", value: measure.typeWord)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var readings: some View {
        let sys = patient.trends.systolic.suffix(6)
        if sys.count > 1 {
            VStack(alignment: .leading, spacing: 10) {
                SectionLabel(text: "Blood pressure on file")
                Panel {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(Array(sys.enumerated()), id: \.element.id) { idx, point in
                            let dia = diastolic(matching: point.date)
                            let high = point.value >= 140 || (dia ?? 0) >= 90
                            HStack(alignment: .firstTextBaseline) {
                                Text(point.date)
                                    .font(Theme.label(12, .regular))
                                    .foregroundStyle(Theme.muted)
                                Spacer()
                                Text(dia != nil
                                     ? "\(Int(point.value))/\(Int(dia!))"
                                     : "\(Int(point.value))/–")
                                    .font(Theme.serif(15, idx == sys.count - 1 ? .semibold : .regular))
                                    .foregroundStyle(high ? Theme.persimmon : Theme.ink)
                            }
                            if idx < sys.count - 1 { Divider().overlay(Theme.hairline) }
                        }
                    }
                }
                // Discrete recorded values, not trend interpretation. Interpreting a
                // stream would drift toward the regulated "pattern" territory.
                Text("Recorded values. Threshold 140/90.")
                    .font(Theme.label(11, .regular)).foregroundStyle(Theme.muted)
            }
        }
    }

    private func diastolic(matching date: String) -> Double? {
        patient.trends.diastolic.first { $0.date == date }?.value
    }

    private func draftOrder(_ action: PatientAction) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel(text: "Draft order · \(action.measure)")
            Panel {
                VStack(alignment: .leading, spacing: 12) {
                    Text(action.providerAction)
                        .font(Theme.serif(16))
                        .foregroundStyle(Theme.ink)
                        .fixedSize(horizontal: false, vertical: true)

                    Divider().overlay(Theme.hairline)

                    DataRow(key: "Satisfies", value: action.measureTitle)
                    DataRow(key: "Why ranked here", value: action.why)
                    DataRow(key: "Sign-off", value: "Required")

                    HStack(spacing: 10) {
                        Button("Accept") {}.buttonStyle(PrimaryButtonStyle())
                        Button("Dismiss") {}.buttonStyle(SecondaryButtonStyle())
                    }
                    .padding(.top, 2)
                }
            }
        }
    }

    @ViewBuilder
    private var conditions: some View {
        // Only the conditions that put this person in a denominator — the full
        // Synthea list is noise on a phone.
        let relevant = patient.conditions.filter { c in
            let l = c.lowercased()
            return l.contains("diabet") || l.contains("hypertens")
                || l.contains("kidney") || l.contains("renal")
        }
        if !relevant.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                SectionLabel(text: "Relevant conditions")
                Panel {
                    VStack(alignment: .leading, spacing: 7) {
                        ForEach(relevant, id: \.self) { c in
                            Text(c.replacingOccurrences(of: " (disorder)", with: ""))
                                .font(Theme.label(13, .regular))
                                .foregroundStyle(Theme.ink)
                        }
                    }
                }
            }
        }
    }
}
