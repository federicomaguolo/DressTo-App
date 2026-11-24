import RealityKit
import SwiftUI

/// Hosts the RealityKit wardrobe scene with a virtual camera, entity tapping and the
/// motion-blur post-process.
struct WardrobeRealityView: View {
    let controller: WardrobeSceneController

    var body: some View {
        RealityView { content in
            Diagnostics.log("wardrobe: RealityView make")
            content.camera = .virtual
            await controller.load()
            content.add(controller.root)
            Diagnostics.log("wardrobe: scene added to view")
            // Rendering effects are left at their defaults: on device, any change to
            // `content.renderingEffects` traps inside RealityKit (ARView.renderCallbacks setter).
            controller.updateSubscription = content.subscribe(to: SceneEvents.Update.self) { event in
                controller.tick(Float(event.deltaTime))
            }
        } placeholder: {
            ScenePlaceholder(title: "Wardrobe")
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

/// Calm beige backdrop shown for the instant a 3D scene takes to build.
struct ScenePlaceholder: View {
    let title: String

    var body: some View {
        ZStack {
            Palette.backdrop
            Text(title)
                .font(.system(size: 15, weight: .light))
                .tracking(4)
                .textCase(.uppercase)
                .foregroundStyle(Palette.taupe)
        }
        .ignoresSafeArea()
    }
}
