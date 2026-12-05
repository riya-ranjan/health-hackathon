import SwiftUI

@main
struct TandemApp: App {
    var body: some Scene {
        WindowGroup {
            RootView(payload: PayloadStore.load())
                .preferredColorScheme(.light)
        }
    }
}
