import SwiftUI
import SwiftData

@main
struct SendBetaApp: App {
    /// Opened once. If the store can't be opened or migrated, the app says so instead of deleting data.
    private let container: Result<ModelContainer, Error> = Result { try SendBetaStore.makeContainer() }

    var body: some Scene {
        WindowGroup {
            switch container {
            case .success(let container):
                RootView()
                    .preferredColorScheme(.light)
                    .modelContainer(container)
            case .failure(let error):
                DataErrorView(error: error)
            }
        }
    }
}

/// Shown instead of wiping data when the database can't be opened (e.g. a missing migration).
struct DataErrorView: View {
    let error: Error

    var body: some View {
        ContentUnavailableView {
            Label("Couldn't open your climbing log", systemImage: "externaldrive.badge.exclamationmark")
        } description: {
            Text("Your routes and attempts are still on this phone and were not deleted. Please update SendBeta, or report this error:\n\n\(error.localizedDescription)")
        }
    }
}
