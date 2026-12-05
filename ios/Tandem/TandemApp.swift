import SwiftUI

@main
struct TandemApp: App {
    init() {
        PatientTypography.styleNavigationChrome()
    }

    var body: some Scene {
        WindowGroup {
            RootView(payload: PayloadStore.load())
                .font(PatientTypography.body)
                .tint(Theme.primary)
                .preferredColorScheme(.light)
        }
    }
}
