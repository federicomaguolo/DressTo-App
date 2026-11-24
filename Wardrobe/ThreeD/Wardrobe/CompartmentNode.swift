import Foundation
import RealityKit
import simd

/// Runtime handle for one interactive compartment: its moving parts, interior and open state.
@MainActor
final class CompartmentNode {
    let spec: CompartmentSpec
    /// Compartment origin (lower-left corner of the opening, on the front plane). Child of the run.
    let root: Entity
    /// Door hinge pivots with their opening direction (+1 / -1). Empty for drawers.
    let pivots: [(entity: Entity, sign: Float)]
    /// Drawer body that slides out along +z. Nil for doors.
    let slider: Entity?
    /// Parent for the clothing cards shown inside.
    let contentAnchor: Entity
    /// Interior LED strip (doors only), faded in as the door opens.
    let led: Entity?
    let runTransform: simd_float4x4
    let slideDistance: Float

    /// Doors swing with a hint of give at the end of their travel; drawers glide on runners and stop
    /// cleanly without bouncing.
    var open: SpringValue
    /// Item identifiers currently rendered inside, used to avoid needless rebuilds.
    var displayedSignature: [String] = []

    init(spec: CompartmentSpec, root: Entity, pivots: [(entity: Entity, sign: Float)], slider: Entity?,
         contentAnchor: Entity, led: Entity?, runTransform: simd_float4x4, slideDistance: Float) {
        self.spec = spec
        self.root = root
        self.pivots = pivots
        self.slider = slider
        self.contentAnchor = contentAnchor
        self.led = led
        self.runTransform = runTransform
        self.slideDistance = slideDistance
        self.open = spec.isDrawer
            ? SpringValue(0, response: 0.55, dampingFraction: 0.96)
            : SpringValue(0, response: 0.68, dampingFraction: 0.88)
        apply()
    }

    var isAnimating: Bool { !open.isSettled }

    /// Pushes the spring value into the entity transforms.
    func apply() {
        let v = open.value
        let angle = spec.openAngle * .pi / 180
        for pivot in pivots {
            pivot.entity.orientation = simd_quatf(angle: pivot.sign * angle * v, axis: [0, 1, 0])
        }
        if let slider {
            slider.position = [0, 0, slideDistance * v]
        }
        if let led {
            led.components.set(OpacityComponent(opacity: min(max(v * 1.8, 0), 1)))
        }
    }

    // MARK: World-space geometry (used for camera framing and lighting)

    /// Converts a compartment-local point (origin at the opening's lower-left front corner) to world space.
    func worldPoint(_ local: SIMD3<Float>) -> SIMD3<Float> {
        runTransform.transformPoint([spec.x + local.x, spec.y + local.y, local.z])
    }

    var worldFrontCenter: SIMD3<Float> { worldPoint([spec.width / 2, spec.height / 2, 0]) }

    /// Outward normal of the fronts (pointing into the room).
    var worldNormal: SIMD3<Float> { simd_normalize(runTransform.transformDirection([0, 0, 1])) }

    var worldRight: SIMD3<Float> { simd_normalize(runTransform.transformDirection([1, 0, 0])) }

    /// Centre of the cavity (or of the pulled-out drawer when open).
    var worldInteriorCenter: SIMD3<Float> {
        let depth = WardrobeLayout.depth
        if spec.isDrawer {
            return worldPoint([spec.width / 2, spec.height * 0.45, slideDistance - depth * 0.42])
        }
        return worldPoint([spec.width / 2, spec.height / 2, -depth * 0.45])
    }
}
