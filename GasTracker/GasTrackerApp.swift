import SwiftUI
import SwiftData

@main
struct GasTrackerApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
                .preferredColorScheme(.dark)
        }
        .modelContainer(for: GasPriceEntry.self)
    }
}

