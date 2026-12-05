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
            VStack(alignment: .leading, spacing: 22) {
                header
                nextSteps
                if patient.actions.isEmpty { allClear }
                footer
            }
            .padding(.horizontal, 20)
            .padding(.top, 18)
            .padding(.bottom, 32)
        }
        .background(Theme.ground)
        .sheet(isPresented: $showAccount) {
            AccountSheet(store: store, patient: patient)
        }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 5) {
                Text(greeting).font(Theme.serif(27, .semibold)).foregroundStyle(Theme.ink)
                Text("From your care team")
                    .font(Theme.label(13, .regular)).foregroundStyle(Theme.muted)
            }
            Spacer()
            Button { showAccount = true } label: {
                Image(systemName: "person.crop.circle")
                    .font(.system(size: 25))
                    .foregroundStyle(Theme.muted)
            }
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
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel(text: patient.actions.count == 1 ? "Your next step" : "Your next steps")
            // At most two. A phone list of chores is not a care plan.
            ForEach(patient.actions.prefix(2)) { action in
                Panel {
                    VStack(alignment: .leading, spacing: 13) {
                        Text(action.patientText)
                            .font(Theme.serif(18))
                            .foregroundStyle(Theme.ink)
                            .fixedSize(horizontal: false, vertical: true)

                        if let reward = action.reward, reward.allowed,
                           let itemName = reward.item, let value = reward.valueUsd {
                            Divider().overlay(Theme.hairline)
                            DataRow(key: "Covered for you", value: itemName)
                            DataRow(key: "Value", value: "$\(Int(value))")
                        }

                        Button("Schedule") {}.buttonStyle(PrimaryButtonStyle())
                    }
                }
            }
        }
    }

    private var allClear: some View {
        Panel {
            VStack(alignment: .leading, spacing: 5) {
                Text("Nothing due").font(Theme.serif(18)).foregroundStyle(Theme.green)
                Text("Your care team will be in touch.")
                    .font(Theme.label(13, .regular)).foregroundStyle(Theme.muted)
            }
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 8) {
            Divider().overlay(Theme.hairline)
            DataRow(key: "Care team", value: "Decides your care")
            DataRow(key: "This app", value: "Reminders only")
        }
    }
}
