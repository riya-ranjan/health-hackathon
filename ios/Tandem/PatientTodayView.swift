import SwiftUI

/// The patient's one or two next steps.
///
/// This side gets no FDA CDS exemption, so nothing here interprets a reading or
/// decides which test is needed. Every item is phrased as relaying what the care
/// team already asked for, which keeps it inside general-wellness territory.
struct PatientTodayView: View {
    let patient: Patient
    let payload: Payload
    let store: AccountStore
    @State private var showAccount = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: CoachTokens.space6) {
                header
                nextSteps
                if patient.actions.isEmpty { allClear }
                footer
            }
            .padding(CoachTokens.space6)
            .frame(maxWidth: CoachTokens.patientWidth)
            .frame(maxWidth: .infinity)
        }
        .foregroundStyle(CoachTokens.text)
        .background(CoachTokens.canvas.ignoresSafeArea())
        .sheet(isPresented: $showAccount) {
            AccountSheet(store: store, patient: patient)
        }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: CoachTokens.space3) {
            VStack(alignment: .leading, spacing: CoachTokens.space1) {
                Text(greeting)
                    .font(CoachTokens.page)
                    .accessibilityAddTraits(.isHeader)
                Text("From your care team")
                    .font(CoachTokens.patientBody)
                    .foregroundStyle(CoachTokens.muted)
            }
            Spacer()
            Button { showAccount = true } label: {
                Image(systemName: "person.crop.circle")
                    .font(CoachTokens.section)
                    .foregroundStyle(CoachTokens.primary)
                    .frame(width: CoachTokens.patientTarget, height: CoachTokens.patientTarget)
                    .background(CoachTokens.surfaceMuted, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Account")
        }
    }

    /// Greet the account holder by the name they gave, not the record's name.
    private var greeting: String {
        let first = store.account?.firstName
            ?? patient.name.split(separator: " ").first.map(String.init)
            ?? "Hello"
        return "Hello, \(first)"
    }

    private var nextSteps: some View {
        VStack(alignment: .leading, spacing: CoachTokens.space3) {
            Text(patient.actions.count == 1 ? "Your next step" : "Your next steps")
                .font(CoachTokens.section)
                .accessibilityAddTraits(.isHeader)
            // At most two. A phone list of chores is not a care plan.
            ForEach(patient.actions.prefix(2)) { action in
                CoachCard {
                    VStack(alignment: .leading, spacing: CoachTokens.space3) {
                        Text(action.patientText)
                            .font(CoachTokens.patientBody)
                            .fixedSize(horizontal: false, vertical: true)

                        if let reward = action.reward, reward.allowed,
                           let itemName = reward.item, let value = reward.valueUsd {
                            Divider().overlay(CoachTokens.border)
                            PatientDetailRow(key: "Covered for you", value: itemName)
                            PatientDetailRow(key: "Value", value: "$\(Int(value))")
                        }

                        Button("Schedule") {}.buttonStyle(CoachButtonStyle())
                    }
                }
            }
        }
    }

    private var allClear: some View {
        CoachCard(tint: VisitTokens.successBackground) {
            VStack(alignment: .leading, spacing: CoachTokens.space1) {
                Text("Nothing due")
                    .font(CoachTokens.patientBody.weight(.semibold))
                    .foregroundStyle(VisitTokens.success)
                Text("Your care team will be in touch.")
                    .font(CoachTokens.patientBody)
                    .foregroundStyle(CoachTokens.muted)
            }
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: CoachTokens.space2) {
            Divider().overlay(CoachTokens.border)
            PatientDetailRow(key: "Care team", value: "Decides your care")
            PatientDetailRow(key: "This app", value: "Reminders only")
        }
    }
}
