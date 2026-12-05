import SwiftUI

/// The two sides of the app sit under different law, so they are deliberately
/// separate surfaces rather than two tabs of one. The switcher exists because
/// this is a demo of both; a shipped build would be one or the other per login.
struct RootView: View {
    let payload: Payload
    // Launch straight into one side with `-patient` / `-provider`, so the demo
    // (and a screenshot run) can open on either without tapping through.
    @State private var side: Side = ProcessInfo.processInfo.arguments.contains("-patient")
        ? .patient : .provider

    enum Side: String, CaseIterable {
        case provider = "Provider"
        case patient  = "Patient"
    }

    var body: some View {
        VStack(spacing: 0) {
            Picker("", selection: $side) {
                ForEach(Side.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 10)
            .background(Theme.ground)

            Divider().overlay(Theme.hairline)

            switch side {
            case .provider:
                ProviderPanelView(payload: payload)
            case .patient:
                PatientTabsView(payload: payload)
            }
        }
        .background(Theme.ground)
    }
}

/// The patient side. Three screens, no clinical interpretation on any of them.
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
                LogReadingView(patient: patient)
                    .tabItem { Label("Log", systemImage: "square.and.pencil") }
                RewardsView(patient: patient, payload: payload)
                    .tabItem { Label("Support", systemImage: "gift") }
            }
            .tint(Theme.ink)
        } else {
            Text("No patient loaded").font(Theme.label(14)).foregroundStyle(Theme.muted)
        }
    }
}
