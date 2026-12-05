import SwiftUI

struct RootView: View {
    let payload: Payload

    var body: some View {
        PatientTabsView(payload: payload)
            .background(Theme.ground)
    }
}

/// The patient side. No clinical interpretation on any screen.
struct PatientTabsView: View {
    let payload: Payload

    /// The demo patient: the highest-ranked person on the worklist, so both
    /// sides of the app are showing the same human.
    private var patient: Patient? {
        guard let first = payload.worklist.first else { return nil }
        return payload.patients[first.patientId]
    }

    var body: some View {
        if let patient {
            TabView {
                PatientTodayView(patient: patient, payload: payload)
                    .tabItem { Label("Today", systemImage: "checkmark.circle") }
                CoachView(patient: patient)
                    .tabItem { Label("Coach", systemImage: "bubble.left.and.bubble.right") }
                LogReadingView(patient: patient)
                    .tabItem { Label("Log", systemImage: "square.and.pencil") }
                VisitsView(patientID: patient.id)
                    .tabItem { Label("Visits", systemImage: "video") }
                RewardsView(patient: patient, payload: payload)
                    .tabItem { Label("Support", systemImage: "gift") }
            }
            .tint(Theme.ink)
        } else {
            Text("No patient loaded").font(Theme.label(14)).foregroundStyle(Theme.muted)
        }
    }
}
