import SwiftData
import SwiftUI

@main struct MyApp: App {
    init() {
        Diagnostics.beginSession()
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .tint(Palette.walnut)
        }
        .modelContainer(for: [ClothingItem.self, Outfit.self])
    }
}
