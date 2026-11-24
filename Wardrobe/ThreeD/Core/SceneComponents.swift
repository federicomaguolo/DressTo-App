import Foundation
import RealityKit

/// Marks the tappable front of a wardrobe compartment.
nonisolated struct CompartmentComponent: Component {
    var compartmentID: String
}

/// Marks a clothing card displayed inside an open compartment (or the outfit studio).
nonisolated struct ClothingCardComponent: Component {
    var itemID: UUID
}

/// Marks a tappable slot of the outfit studio cabinet.
nonisolated struct OutfitSlotComponent: Component {
    var slot: OutfitSlot
}

@MainActor
enum SceneComponents {
    private static var registered = false

    static func register() {
        guard !registered else { return }
        registered = true
        CompartmentComponent.registerComponent()
        ClothingCardComponent.registerComponent()
        OutfitSlotComponent.registerComponent()
    }
}

extension Entity {
    /// Walks up the hierarchy until it finds a component of the given type.
    func firstAncestor<C: Component>(with type: C.Type) -> (Entity, C)? {
        var current: Entity? = self
        while let entity = current {
            if let component = entity.components[type] { return (entity, component) }
            current = entity.parent
        }
        return nil
    }

    /// Makes the entity hit-testable for SwiftUI entity-targeted gestures.
    func makeTappable(boxSize: SIMD3<Float>, center: SIMD3<Float> = .zero) {
        components.set(InputTargetComponent())
        components.set(CollisionComponent(shapes: [ShapeResource.generateBox(size: boxSize).offsetBy(translation: center)]))
    }

    /// Applies the image based light to every model in the hierarchy.
    func applyImageBasedLight(from light: Entity) {
        if components.has(ModelComponent.self) {
            components.set(ImageBasedLightReceiverComponent(imageBasedLight: light))
        }
        for child in children { child.applyImageBasedLight(from: light) }
    }
}

/// Critically-damped / under-damped spring, parameterised like SwiftUI's `spring(response:dampingFraction:)`.
nonisolated struct SpringValue {
    var value: Float
    var velocity: Float = 0
    var target: Float
    var response: Float
    var dampingFraction: Float

    init(_ value: Float, response: Float = 0.5, dampingFraction: Float = 1) {
        self.value = value
        self.target = value
        self.response = response
        self.dampingFraction = dampingFraction
    }

    var isSettled: Bool { abs(value - target) < 0.0004 && abs(velocity) < 0.0008 }

    mutating func update(_ dt: Float) {
        guard !isSettled else {
            value = target
            velocity = 0
            return
        }
        let omega = 2 * Float.pi / max(response, 0.01)
        let stiffness = omega * omega
        let damping = 2 * omega * dampingFraction
        var remaining = min(dt, 0.1)
        while remaining > 0 {
            let h = min(remaining, 1.0 / 240.0)
            let force = -stiffness * (value - target) - damping * velocity
            velocity += force * h
            value += velocity * h
            remaining -= h
        }
    }

    mutating func snap(to newValue: Float) {
        value = newValue
        target = newValue
        velocity = 0
    }
}
