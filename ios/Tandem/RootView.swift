import SwiftUI

/// The iPhone app is the PATIENT side. The provider panel is a web app, which
/// is the right split: a clinician works a 100-patient list on a desktop, and
/// the two sides sit under different law anyway — the provider view is
/// Non-Device CDS under 21st Century Cures 520(o)(1)(E), while anything
/// recommending to a patient is a device unless it stays inside General
/// Wellness. Keeping them in separate apps makes that boundary structural
/// rather than a matter of which tab is selected.
///
/// There is no provider screen left in this target: the iOS provider views were
/// removed when the clinician panel moved to the web, so `-provider` no longer
/// does anything. Run `tandem serve` for that side.
struct RootView: View {
    let payload: Payload
    @State private var store = AccountStore()

    var body: some View {
        Group {
            if store.isSignedIn {
                PatientTabsView(payload: payload, store: store)
            } else {
                WelcomeView(store: store, payload: payload)
            }
        }
        .background(CoachTokens.canvas.ignoresSafeArea())
    }
}

/// The patient side. No clinical interpretation on any screen.
struct PatientTabsView: View {
    let payload: Payload
    let store: AccountStore
    @State private var tab = PatientTabsView.initialTab()

    /// The record this account is linked to, falling back to the top of the
    /// worklist so the demo always has something to show.
    /// `-coach`, `-log`, `-visits`, `-support` open straight to one tab, so a
    /// walkthrough does not start with tapping.
    private static func initialTab() -> Int {
        let args = ProcessInfo.processInfo.arguments
        for (flag, index) in [("-coach", 1), ("-log", 2), ("-visits", 3), ("-support", 4)]
        where args.contains(flag) { return index }
        return 0
    }

    private var patient: Patient? {
        if let id = store.account?.linkedPatientId, let p = payload.patients[id] { return p }
        guard let first = payload.worklist.first else { return nil }
        return payload.patients[first.patientId]
    }

    var body: some View {
        if let patient {
            TabView(selection: $tab) {
                Group {
                    PatientTodayView(patient: patient, payload: payload, store: store)
                        .tabItem { Label("Today", systemImage: "checkmark.circle") }
                        .tag(0)
                    CoachView(patient: patient)
                        .tabItem { Label("Coach", systemImage: "bubble.left.and.bubble.right") }
                        .tag(1)
                    LogReadingView(patient: patient)
                        .tabItem { Label("Log", systemImage: "square.and.pencil") }
                        .tag(2)
                    VisitsView(patientID: patient.id)
                        .tabItem { Label("Visits", systemImage: "video") }
                        .tag(3)
                    RewardsView(patient: patient, payload: payload)
                        .tabItem { Label("Support", systemImage: "gift") }
                        .tag(4)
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
