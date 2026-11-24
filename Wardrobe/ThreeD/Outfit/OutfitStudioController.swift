import Foundation
import Observation
import RealityKit
import SwiftUI
import UIKit
import simd

/// The outfit composition environment: an empty walnut armoire on a softly lit set. Six frosted
/// glass plates (hat, top, pants, shoes, two accessories) mark where pieces go; choosing a piece
/// replaces its plate with the garment itself.
@MainActor
@Observable
final class OutfitStudioController {
    private(set) var isReady = false
    /// Slot whose picker is open (pulses gently in 3D).
    var highlightedSlot: OutfitSlot?

    @ObservationIgnored var onSlotTapped: ((OutfitSlot) -> Void)?
    @ObservationIgnored let root = Entity()
    @ObservationIgnored var updateSubscription: EventSubscription?
    @ObservationIgnored var viewSize = CGSize(width: 402, height: 874)

    @ObservationIgnored private let camera = PerspectiveCamera()
    @ObservationIgnored private var slots: [OutfitSlot: SlotNode] = [:]
    @ObservationIgnored private var orbit = SpringValue(0, response: 0.85, dampingFraction: 0.9)
    @ObservationIgnored private var isOrbiting = false
    @ObservationIgnored private var time: Float = 0
    @ObservationIgnored private var hangerMeshes: (wood: MeshResource?, hook: MeshResource?) = (nil, nil)
    @ObservationIgnored private var materials: SceneMaterials?
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var pendingSelection: [OutfitSlot: ItemVisual] = [:]

    private static let pivot: SIMD3<Float> = [0, 1.18, -0.28]
    private static let cameraDistance: Float = 3.3
    private static let horizontalFOV: Float = 41

    /// Where each slot sits inside the cabinet (centre, card size, whether it hangs from a hanger).
    struct SlotLayout {
        let center: SIMD3<Float>
        let size: Float
        let hangs: Bool
    }

    static let layout: [OutfitSlot: SlotLayout] = [
        .hat: SlotLayout(center: [0, 2.03, -0.24], size: 0.34, hangs: false),
        .top: SlotLayout(center: [0, 1.43, -0.25], size: 0.56, hangs: true),
        .pants: SlotLayout(center: [0, 0.79, -0.25], size: 0.5, hangs: true),
        .shoes: SlotLayout(center: [0, 0.29, -0.22], size: 0.36, hangs: false),
        .accessory1: SlotLayout(center: [-0.69, 1.225, -0.24], size: 0.23, hangs: false),
        .accessory2: SlotLayout(center: [0.69, 1.225, -0.24], size: 0.23, hangs: false)
    ]

    init() {
        root.name = "studio-root"
        camera.camera.near = 0.02
        camera.camera.far = 40
        camera.camera.fieldOfViewOrientation = .vertical
        root.addChild(camera)
        applyCamera()
    }

    // MARK: Loading

    func load() async {
        if isReady { return }
        if let loadTask { await loadTask.value; return }
        let task = Task { @MainActor in
            Diagnostics.log("studio: load start")
            SceneComponents.register()
            let materials = await SceneMaterials.load()
            Diagnostics.log("studio: materials ready")
            self.materials = materials
            hangerMeshes = InteriorDisplay.makeHangerMeshes()
            let builder = OutfitStudioBuilder(materials: materials)
            root.addChild(builder.buildSet())
            root.addChild(builder.buildCabinet())
            builder.buildLights(into: root)
            for slot in OutfitSlot.allCases {
                let node = makeSlot(slot, materials: materials)
                slots[slot] = node
                root.addChild(node.anchor)
            }
            if let environment = await SceneMaterials.environment() {
                let ibl = Entity()
                ibl.components.set(ImageBasedLightComponent(source: .single(environment), intensityExponent: 1.25))
                root.addChild(ibl)
                root.applyImageBasedLight(from: ibl)
            }
            isReady = true
            Diagnostics.log("studio: ready")
            let pending = pendingSelection
            await setSelection(pending)
        }
        loadTask = task
        await task.value
    }

    // MARK: Slots

    private final class SlotNode {
        let slot: OutfitSlot
        let anchor: Entity
        let plate: Entity
        var card: ModelEntity?
        var hanger: Entity?
        var itemID: UUID?
        var presence = SpringValue(0, response: 0.5, dampingFraction: 0.82)

        init(slot: OutfitSlot, anchor: Entity, plate: Entity) {
            self.slot = slot
            self.anchor = anchor
            self.plate = plate
        }
    }

    private func makeSlot(_ slot: OutfitSlot, materials: SceneMaterials) -> SlotNode {
        let layout = Self.layout[slot]!
        let anchor = Entity()
        anchor.name = "slot.\(slot.rawValue)"
        anchor.position = layout.center
        anchor.components.set(OutfitSlotComponent(slot: slot))
        anchor.makeTappable(boxSize: [layout.size * 1.1, layout.size * 1.1, 0.12])

        let plate = Entity()
        let plateSize = layout.size * 0.78
        let glass = ModelEntity(mesh: .generatePlane(width: plateSize, height: plateSize, cornerRadius: plateSize * 0.16),
                                materials: [materials.frostedGlass])
        plate.addChild(glass)
        if let icon = Self.iconMaterial(for: slot) {
            let iconEntity = ModelEntity(mesh: .generatePlane(width: plateSize * 0.56, height: plateSize * 0.56), materials: [icon])
            iconEntity.position.z = 0.004
            plate.addChild(iconEntity)
        }
        anchor.addChild(plate)

        if layout.hangs, let wood = hangerMeshes.wood, let hook = hangerMeshes.hook {
            // An empty hanger waits on the rail even before a piece is chosen.
            let hanger = Entity()
            hanger.addChild(ModelEntity(mesh: wood, materials: [materials.walnutInterior]))
            hanger.addChild(ModelEntity(mesh: hook, materials: [materials.brass]))
            hanger.position = [0, layout.size / 2 + 0.075, -0.018]
            anchor.addChild(hanger)
        }
        return SlotNode(slot: slot, anchor: anchor, plate: plate)
    }

    /// Renders the slot's line icon into a translucent texture.
    private static func iconMaterial(for slot: OutfitSlot) -> UnlitMaterial? {
        let renderer = ImageRenderer(content:
            CategoryIcon(glyph: slot.glyph, size: 120, weight: .ultraLight)
                .foregroundStyle(Color(red: 0.42, green: 0.33, blue: 0.26))
                .frame(width: 200, height: 200)
        )
        renderer.scale = 1
        renderer.isOpaque = false
        guard let cgImage = renderer.cgImage,
              let texture = try? TextureResource(image: cgImage, withName: "slot-icon-\(slot.rawValue)",
                                                 options: .init(semantic: .color)) else { return nil }
        var material = UnlitMaterial()
        material.color = .init(tint: UIColor(white: 1, alpha: 0.85), texture: MaterialParameters.Texture(texture))
        material.blending = .transparent(opacity: 0.8)
        return material
    }

    /// Applies the composed outfit: slot → item (nil clears the slot). Changed slots load their
    /// textures concurrently and each piece appears as soon as it is ready.
    func setSelection(_ selection: [OutfitSlot: ItemVisual]) async {
        pendingSelection = selection
        guard isReady else { return }
        var toLoad: [(SlotNode, ItemVisual)] = []
        for slot in OutfitSlot.allCases {
            guard let node = slots[slot] else { continue }
            let visual = selection[slot]
            if visual?.id == node.itemID { continue }
            node.itemID = visual?.id
            if let visual {
                toLoad.append((node, visual))
            } else {
                node.presence.target = 0
            }
        }
        await withTaskGroup(of: Void.self) { group in
            for (node, visual) in toLoad {
                group.addTask { @MainActor in
                    let material = await ItemTextureCache.shared.material(for: visual)
                    guard let material, node.itemID == visual.id else { return }
                    self.installCard(material, in: node)
                }
            }
        }
    }

    /// Warms the texture cache for pieces about to be offered in a picker.
    func prefetch(_ visuals: [ItemVisual]) {
        for visual in visuals.prefix(12) {
            Task { _ = await ItemTextureCache.shared.texture(for: visual) }
        }
    }

    private func installCard(_ material: PhysicallyBasedMaterial, in node: SlotNode) {
        let layout = Self.layout[node.slot]!
        node.card?.removeFromParent()
        let card = ModelEntity(mesh: .generatePlane(width: layout.size, height: layout.size), materials: [material])
        card.components.set(OutfitSlotComponent(slot: node.slot))
        card.position.z = 0.01
        card.scale = [0.72, 0.72, 1]
        card.components.set(OpacityComponent(opacity: 0))
        node.anchor.addChild(card)
        node.card = card
        node.presence.value = 0
        node.presence.target = 1
    }

    // MARK: Interaction

    func handleTap(on entity: Entity) {
        guard let (_, component) = entity.firstAncestor(with: OutfitSlotComponent.self) else { return }
        Haptics.select()
        onSlotTapped?(component.slot)
    }

    func updateOrbit(translation: CGFloat) {
        isOrbiting = true
        let width = Float(max(viewSize.width, 1))
        let raw = -Float(translation) / width * 0.9
        orbit.value = raw / (1 + abs(raw) * 1.4)   // soft limit
        orbit.target = orbit.value
    }

    func endOrbit() {
        isOrbiting = false
        orbit.target = 0
    }

    // MARK: Frame update

    func tick(_ dt: Float) {
        time += dt
        if !isOrbiting { orbit.update(dt) }
        for node in slots.values {
            node.presence.update(dt)
            let p = node.presence.value
            let pulse: Float = (highlightedSlot == node.slot && node.itemID == nil) ? 0.06 * (1 + sin(time * 4)) : 0
            node.plate.scale = SIMD3(repeating: max(0.001, (1 - 0.35 * p) * (1 + pulse)))
            node.plate.components.set(OpacityComponent(opacity: max(0, 1 - p * 1.4)))
            if let card = node.card {
                let s = max(0.001, 0.72 + 0.28 * p)
                card.scale = [s, s, 1]
                card.components.set(OpacityComponent(opacity: min(1, max(0, p))))
                if node.presence.isSettled && node.presence.target == 0 {
                    card.removeFromParent()
                    node.card = nil
                }
            }
        }
        applyCamera()
    }

    private func applyCamera() {
        let yaw = orbit.value
        let p = Self.pivot
        let d = Self.cameraDistance
        camera.position = [p.x + sin(yaw) * d, p.y + 0.04, p.z + cos(yaw) * d]
        camera.orientation = simd_quatf(angle: yaw, axis: [0, 1, 0]) * simd_quatf(angle: -0.012, axis: [1, 0, 0])
        camera.camera.fieldOfViewInDegrees = WardrobeSceneController.verticalFOV(horizontal: Self.horizontalFOV, size: viewSize)
    }
}
