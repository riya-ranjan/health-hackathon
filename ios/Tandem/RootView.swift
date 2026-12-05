import SwiftUI

/// The iPhone app is the PATIENT side. The provider panel is a web app, which
/// is the right split: a clinician works a 100-patient list on a desktop, and
/// the two sides sit under different law anyway — the provider view is
/// Non-Device CDS under 21st Century Cures 520(o)(1)(E), while anything
/// recommending to a patient is a device unless it stays inside General
/// Wellness. Keeping them in separate apps makes that boundary structural
/// rather than a matter of which tab is selected.
///
/// The provider views remain in the target and open with `-provider`, as a
/// fallback if the web app is not to hand during a demo.
struct RootView: View {
    let payload: Payload
    @State private var store = AccountStore()

    private var providerFallback: Bool {
        ProcessInfo.processInfo.arguments.contains("-provider")
            || ProcessInfo.processInfo.arguments.contains("-detail")
    }

    var body: some View {
        Group {
            if providerFallback {
                ProviderPanelView(payload: payload)
            } else if store.isSignedIn {
                PatientTabsView(payload: payload, store: store)
            } else {
                WelcomeView(store: store, payload: payload)
            }
        }
        .background((providerFallback ? Theme.ground : CoachTokens.canvas).ignoresSafeArea())
    }
}

/// The patient side. No clinical interpretation on any screen.
struct PatientTabsView: View {
    let payload: Payload
    let store: AccountStore

    /// The record this account is linked to, falling back to the top of the
    /// worklist so the demo always has something to show.
    private var patient: Patient? {
        if let id = store.account?.linkedPatientId, let p = payload.patients[id] { return p }
        guard let first = payload.worklist.first else { return nil }
        return payload.patients[first.patientId]
    }

    var body: some View {
        if let patient {
            TabView {
                Group {
                    PatientTodayView(patient: patient, payload: payload, store: store)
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
                .toolbarBackground(CoachTokens.surface, for: .tabBar)
                .toolbarBackground(.visible, for: .tabBar)
            }
            .tint(CoachTokens.primary)
        } else {
            Text("No record linked")
                .font(CoachTokens.patientBody)
                .foregroundStyle(CoachTokens.muted)
        }
    }
}
