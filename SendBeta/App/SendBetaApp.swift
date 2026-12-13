import SwiftUI
import SwiftData

@main
struct SendBetaApp: App {
    var body: some Scene {
        WindowGroup {
            RootView()
                .preferredColorScheme(.light)
        }
        .modelContainer(for: [Gym.self, Route.self, Attempt.self])
    }
}
