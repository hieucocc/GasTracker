import SwiftUI
import SwiftData

@main
struct GasTrackerApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
        .modelContainer(for: GasPriceEntry.self)
    }
}

