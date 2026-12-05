import SwiftUI

struct CoachProgressView: View {
    let patientID: String
    let correction: (CoachEntry) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var record = CoachRecord()
    @State private var loadFailed = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: CoachTokens.space4) {
                    Text("Your progress")
                        .font(CoachTokens.page)
                        .accessibilityAddTraits(.isHeader)
                    Text("See your care-plan goal and what you’ve reported in your check-ins.")
                        .font(CoachTokens.patientBody)
                        .foregroundStyle(CoachTokens.muted)
                    if loadFailed {
                        Text("Couldn’t load your check-ins. Close this screen and try again.")
                            .foregroundStyle(CoachTokens.warning)
                    } else {
                        goal
                        history
                    }
                }
                .frame(maxWidth: CoachTokens.patientWidth)
                .padding(CoachTokens.space4)
                .frame(maxWidth: .infinity)
            }
            .background(CoachTokens.canvas.ignoresSafeArea())
            .foregroundStyle(CoachTokens.text)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", action: { dismiss() })
                        .frame(minHeight: CoachTokens.patientTarget)
                }
            }
        }
        .tint(CoachTokens.primary)
        .environment(\.colorScheme, .light)
        .onAppear {
            do {
                record = try CoachStore(patientID: patientID).load()
            } catch {
                loadFailed = true
            }
        }
    }

    private var goal: some View {
        CoachCard(tint: CoachTokens.surfaceMuted) {
            VStack(alignment: .leading, spacing: CoachTokens.space2) {
                Text("Care-plan goal")
                    .font(CoachTokens.section)
                    .accessibilityAddTraits(.isHeader)
                if let plan = record.carePlan {
                    Text("\(plan.movementMinutesPerDay) minutes of movement per day")
                        .font(CoachTokens.patientBody.weight(.medium))
                    if let progress = record.latestMovementToday() {
                        ProgressView(value: Double(min(progress, plan.movementMinutesPerDay)),
                                     total: Double(plan.movementMinutesPerDay)) {
                            Text("\(progress) of \(plan.movementMinutesPerDay) minutes reported today")
                                .font(CoachTokens.label)
                        }
                    } else {
                        Text("No movement reported yet today.")
                            .font(CoachTokens.label)
                    }
                    Text("From your demo care plan")
                        .font(CoachTokens.label)
                        .foregroundStyle(CoachTokens.muted)
                } else {
                    Text("No clinician-approved goal is available in this demo.")
                        .font(CoachTokens.patientBody)
                }
            }
        }
    }

    private var history: some View {
        VStack(alignment: .leading, spacing: CoachTokens.space3) {
            Text("Check-in history")
                .font(CoachTokens.section)
                .accessibilityAddTraits(.isHeader)
            if record.currentEntries.isEmpty {
                Text("Nothing logged yet. Confirm a report in Coach to see it here.")
                    .font(CoachTokens.patientBody)
                    .foregroundStyle(CoachTokens.muted)
            }
            ForEach(record.currentEntries.sorted { $0.observedAt > $1.observedAt }) { entry in
                CoachCard {
                    VStack(alignment: .leading, spacing: CoachTokens.space3) {
                        Text(entry.observedAt, format: .dateTime.month(.wide).day().year())
                            .font(CoachTokens.patientBody.weight(.semibold))
                        Text(entry.requestedReview ? "Demo review request · Not sent" : "Patient-reported")
                            .font(CoachTokens.label)
                            .foregroundStyle(CoachTokens.muted)
                        CoachMetricsView(capture: entry.capture)
                        if entry.supersedes != nil {
                            Text("Corrected at \(entry.loggedAt.formatted(date: .abbreviated, time: .shortened))")
                                .font(CoachTokens.label)
                                .foregroundStyle(CoachTokens.muted)
                        }
                        if entry.message != nil {
                            Button("Correct this check-in") { correction(entry) }
                                .buttonStyle(CoachButtonStyle(primary: false))
                        }
                    }
                }
            }
        }
    }
}

struct CoachMetricsView: View {
    let capture: CoachCapture

    var body: some View {
        ForEach(capture.topics) { topic in
            if let detail = capture.detail(for: topic) {
                VStack(alignment: .leading, spacing: CoachTokens.space1) {
                    Text(topic.rawValue)
                        .font(CoachTokens.label.weight(.semibold))
                        .foregroundStyle(CoachTokens.muted)
                    Text(detail)
                        .font(CoachTokens.patientBody)
                        .foregroundStyle(CoachTokens.text)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}
