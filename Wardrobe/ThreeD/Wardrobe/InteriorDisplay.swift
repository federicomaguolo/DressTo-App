import Foundation
import RealityKit
import simd

/// Places the user's photographed pieces inside a compartment: on hangers along the rail, standing
/// on shelves, or laid out in the drawer (velvet cells for accessories, fenced tray for shoes).
@MainActor
final class InteriorDisplay {
    private let materials: SceneMaterials
    private let cardMesh: MeshResource
    private let hangerWood: MeshResource?
    private let hangerHook: MeshResource?

    init(materials: SceneMaterials) {
        self.materials = materials
        cardMesh = MeshResource.generatePlane(width: 1, height: 1)
        let meshes = Self.makeHangerMeshes()
        hangerWood = meshes.wood
        hangerHook = meshes.hook
    }

    /// Rebuilds the contents of `node`. Safe to call repeatedly; it skips work when nothing changed.
    func populate(_ node: CompartmentNode, with visuals: [ItemVisual]) async {
        let signature = visuals.map(\.id.uuidString)
        if signature == node.displayedSignature && !node.contentAnchor.children.isEmpty { return }
        node.displayedSignature = signature

        var cards: [(ItemVisual, PhysicallyBasedMaterial)] = []
        for visual in visuals.prefix(maxVisibleItems(for: node.spec)) {
            if let material = await ItemTextureCache.shared.material(for: visual) {
                cards.append((visual, material))
            }
        }
        // The compartment might have been repopulated while textures loaded.
        guard node.displayedSignature == signature else { return }
        node.contentAnchor.children.removeAll()

        switch node.spec.interior {
        case .hanging: layoutHanging(node, cards)
        case .shelves: layoutShelves(node, cards)
        case .drawer, .velvetGrid, .shoeTray: layoutDrawer(node, cards)
        }
    }

    private func maxVisibleItems(for spec: CompartmentSpec) -> Int {
        switch spec.interior {
        case .hanging: return 5
        case .shelves: return InteriorGeometry.shelfLevels(for: spec).count * max(1, Int((spec.width - 0.06) / 0.24))
        case .velvetGrid:
            let floor = InteriorGeometry.drawerFloor(for: spec)
            return max(2, Int((floor.x1 - floor.x0) / 0.13)) * max(2, Int((floor.z1 - floor.z0) / 0.13))
        case .drawer, .shoeTray:
            let floor = InteriorGeometry.drawerFloor(for: spec)
            return max(1, Int((floor.x1 - floor.x0) / 0.2)) * 2
        }
    }

    // MARK: Hanging

    private func layoutHanging(_ node: CompartmentNode, _ cards: [(ItemVisual, PhysicallyBasedMaterial)]) {
        let spec = node.spec
        let railY = InteriorGeometry.railHeight(for: spec)
        let railZ = -WardrobeLayout.depth / 2 + 0.02
        let count = max(cards.count, cards.isEmpty ? 3 : 0)
        let cardWidth = min(0.46, spec.width * 0.8) * (spec.category == .pants ? 0.86 : 1)
        let available = max(0, spec.width - cardWidth * 0.6 - 0.08)
        let spacing: Float = count > 1 ? min(0.15, available / Float(count - 1)) : 0

        for i in 0..<count {
            let offset = Float(i) - Float(count - 1) / 2
            let x = spec.width / 2 + offset * spacing
            let z = railZ + 0.05 - Float(i) * 0.03
            let hanger = Entity()
            hanger.position = [x, railY, z]
            hanger.orientation = simd_quatf(angle: offset * 0.06, axis: [0, 1, 0])
            if let wood = hangerWood {
                hanger.addChild(ModelEntity(mesh: wood, materials: [materials.walnutInterior]))
            }
            if let hook = hangerHook {
                hanger.addChild(ModelEntity(mesh: hook, materials: [materials.brass]))
            }
            if i < cards.count {
                let (visual, material) = cards[i]
                let height = min(cardWidth, railY - 0.16)
                let card = makeCard(visual, material, size: [cardWidth, height])
                card.position = [0, -0.075 - height / 2, 0.018]
                hanger.addChild(card)
            }
            node.contentAnchor.addChild(hanger)
        }
    }

    // MARK: Shelves

    private func layoutShelves(_ node: CompartmentNode, _ cards: [(ItemVisual, PhysicallyBasedMaterial)]) {
        let spec = node.spec
        let levels = InteriorGeometry.shelfLevels(for: spec)
        let perLevel = max(1, Int((spec.width - 0.06) / 0.24))
        let slot = (spec.width - 0.06) / Float(perLevel)
        for (index, entry) in cards.enumerated() {
            let level = index / perLevel
            guard level < levels.count else { break }
            let column = index % perLevel
            let top = levels[level] + (level == 0 ? 0.0 : 0.011)
            let nextLevel = level + 1 < levels.count ? levels[level + 1] - 0.011 : spec.height - 0.03
            let size = min(slot - 0.03, nextLevel - top - 0.04, 0.3)
            let card = makeCard(entry.0, entry.1, size: [size, size])
            card.position = [0.03 + slot * (Float(column) + 0.5), top + size / 2 + 0.004, -WardrobeLayout.depth / 2]
            card.orientation = simd_quatf(angle: -0.08, axis: [1, 0, 0])
            node.contentAnchor.addChild(card)
        }
    }

    // MARK: Drawers

    private func layoutDrawer(_ node: CompartmentNode, _ cards: [(ItemVisual, PhysicallyBasedMaterial)]) {
        let spec = node.spec
        let floor = InteriorGeometry.drawerFloor(for: spec)
        let width = floor.x1 - floor.x0, depth = floor.z1 - floor.z0
        let columns: Int, rows: Int
        switch spec.interior {
        case .velvetGrid:
            columns = max(2, Int(width / 0.13)); rows = max(2, Int(depth / 0.13))
        default:
            columns = max(1, Int(width / 0.2)); rows = 2
        }
        let cellW = width / Float(columns), cellD = depth / Float(rows)
        // Pieces rest on an inclined display tray, reclined toward the viewer who looks down
        // into the open drawer.
        let tilt: Float = -0.82
        let fence = spec.interior == .shoeTray

        for (index, entry) in cards.enumerated() {
            let row = index / columns, column = index % columns
            guard row < rows else { break }
            let fill: Float = spec.interior == .velvetGrid ? 0.86 : 0.9
            // A reclined card's footprint along z is size·sin(|tilt|); keep it inside its cell.
            let footprint = max(abs(sin(tilt)), 0.35)
            let size = min(cellW * fill, cellD * fill / footprint, 0.34)
            let x: Float
            if spec.interior == .velvetGrid {
                // Stay inside the divider cells, filling outward from the middle.
                let order = (0..<columns).sorted { abs(Float($0) - Float(columns - 1) / 2) < abs(Float($1) - Float(columns - 1) / 2) }
                x = floor.x0 + cellW * (Float(order[column]) + 0.5)
            } else {
                // Centre partially filled rows.
                let inRow = min(columns, cards.count - row * columns)
                x = (floor.x0 + floor.x1) / 2 + (Float(column) - Float(inRow - 1) / 2) * cellW
            }
            // Fill from the back row so the drawer front never hides the first pieces.
            let zBack = floor.z0 + (fence ? 0.0 : 0.01)
            let z = min(zBack + cellD * (Float(row) + 0.5), floor.z1 - (fence ? 0.06 : 0.02) - cellD * 0.3)
            let card = makeCard(entry.0, entry.1, size: [size, size])
            let angle = tilt
            // Rest the bottom edge on the liner: centre height = half the card's projected height.
            let lift = size / 2 * cos(angle)
            card.position = [x, floor.y + 0.002 + Float(index) * 0.0004 + lift, z]
            card.orientation = simd_quatf(angle: angle, axis: [1, 0, 0])
            node.contentAnchor.addChild(card)
        }
    }

    // MARK: Cards

    private func makeCard(_ visual: ItemVisual, _ material: PhysicallyBasedMaterial, size: SIMD2<Float>) -> ModelEntity {
        let card = ModelEntity(mesh: cardMesh, materials: [material])
        card.name = "card.\(visual.id.uuidString)"
        card.scale = [size.x, size.y, 1]
        card.components.set(ClothingCardComponent(itemID: visual.id))
        card.makeTappable(boxSize: [1, 1, 0.02])
        return card
    }

    // MARK: Hanger geometry

    static func makeHangerMeshes() -> (wood: MeshResource?, hook: MeshResource?) {
        var wood = MeshBuilder()
        let z: Float = 0.014
        for side: Float in [-1, 1] {
            wood.cylinder(from: [0, -0.044, z], to: [side * 0.1, -0.068, z], radius: 0.0085, segments: 14)
            wood.cylinder(from: [side * 0.1, -0.068, z], to: [side * 0.196, -0.09, z], radius: 0.0085, segments: 14)
        }
        wood.cylinder(from: [-0.186, -0.094, z], to: [0.186, -0.094, z], radius: 0.0045, segments: 12)
        var hook = MeshBuilder()
        hook.cylinder(from: [0, -0.046, z], to: [0, 0.017, z], radius: 0.0024, segments: 10)
        hook.cylinder(from: [0, 0.017, z], to: [0, 0.017, -z], radius: 0.0024, segments: 10)
        hook.cylinder(from: [0, 0.017, -z], to: [0, 0.002, -z], radius: 0.0024, segments: 10)
        return (try? wood.makeMesh(name: "hanger-wood"), try? hook.makeMesh(name: "hanger-hook"))
    }
}
