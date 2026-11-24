import RealityKit
import SwiftUI

/// Hosts the outfit studio's own RealityKit environment.
struct OutfitRealityView: View {
    let controller: OutfitStudioController

    var body: some View {
        RealityView { content in
            Diagnostics.log("studio: RealityView make")
            content.camera = .virtual
            await controller.load()
            content.add(controller.root)
            Diagnostics.log("studio: scene added to view")
            controller.updateSubscription = content.subscribe(to: SceneEvents.Update.self) { event in
                controller.tick(Float(event.deltaTime))
            }
        } placeholder: {
            ScenePlaceholder(title: "Outfit Studio")
        }
        .gesture(
            SpatialTapGesture()
                .targetedToAnyEntity()
                .onEnded { value in controller.handleTap(on: value.entity) }
        )
        .onGeometryChange(for: CGSize.self) { proxy in
            proxy.size
        } action: { size in
            controller.viewSize = size
        }
        .ignoresSafeArea()
    }
}
