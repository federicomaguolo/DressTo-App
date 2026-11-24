import SwiftData
import SwiftUI

/// Root of the app: navigation container around the two stacked 3D environments.
struct ContentView: View {
    @State private var app = AppModel()
    @Query private var outfits: [Outfit]

    var body: some View {
        @Bindable var app = app
        NavigationStack(path: $app.path) {
            EnvironmentPager()
                .toolbar(.hidden, for: .navigationBar)
                .navigationDestination(for: AppRoute.self) { route in
                    switch route {
                    case .savedItems:
                        SavedItemsView()
                    case .outfit(let id):
                        if let outfit = outfits.first(where: { $0.id == id }) {
                            OutfitDetailView(outfit: outfit)
                        } else {
                            ContentUnavailableView("Outfit not found", systemImage: "hanger")
                        }
                    }
                }
        }
        .environment(app)
        .fullScreenCover(item: $app.capture) { request in
            CaptureFlowView(request: request) { item in app.didAdd(item) }
        }
    }
}

#Preview {
    ContentView()
        .modelContainer(for: [ClothingItem.self, Outfit.self], inMemory: true)
}
