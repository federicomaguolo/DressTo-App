import Foundation
import simd

// The architecture of the walk-in wardrobe, reproduced from the reference drawing:
// a U-shaped room with a back wall of cabinetry (tall door columns flanking a central bank of
// drawers around a pair of doors), two side wings (tall door, a tower of small drawers, a tall
// door over two drawers, small boxes over a narrow door), a large round ceiling light and a
// tufted ottoman in the middle. All measurements are meters.

nonisolated enum WardrobeWall: String, CaseIterable, Sendable {
    case left, back, right

    var title: String {
        switch self {
        case .left: "Left Wing"
        case .back: "Main Wall"
        case .right: "Right Wing"
        }
    }
}

nonisolated enum HingeSide: Sendable, Hashable { case left, right }

nonisolated enum FrontKind: Sendable, Hashable {
    case door(HingeSide)
    case doubleDoor
    case drawer
}

nonisolated enum InteriorStyle: Sendable, Hashable {
    /// Brass rail with hangers (shirts, coats, trousers).
    case hanging
    /// Walnut shelves (bags, boots).
    case shelves
    /// Drawer lined with linen; pieces lie folded.
    case drawer
    /// Velvet tray with a grid of dividers (jewellery, watches, eyewear).
    case velvetGrid
    /// Slanted shoe tray with a brass fence.
    case shoeTray
}

nonisolated enum HandleStyle: Sendable, Hashable {
    /// Push-to-open front.
    case none
    /// Round brass knob placed at `anchor` × front height (from the bottom), near the free edge.
    case knob(anchor: Float)
    /// Horizontal brass bar pull centred on the front.
    case bar
    /// Upright brass bar pull near the free edge of a tall door, centred `centerY` m above the floor.
    case verticalBar(centerY: Float, length: Float)

    /// Hardware for the side-wing fronts: upright pulls at hand height on tall doors, a knob near the
    /// top of low doors, bar pulls on drawers.
    static func wingDefault(kind: FrontKind, y0: Float, y1: Float) -> HandleStyle {
        switch kind {
        case .drawer:
            return .bar
        case .door, .doubleDoor:
            if y1 - y0 > 1.4 { return .verticalBar(centerY: min(max(1.12, y0 + 0.3), y1 - 0.3), length: 0.34) }
            return .knob(anchor: 0.86)
        }
    }
}

nonisolated struct CompartmentSpec: Identifiable, Sendable, Hashable {
    let id: String
    let wall: WardrobeWall
    let title: String
    let category: ClothingCategory
    let kind: FrontKind
    let interior: InteriorStyle
    let handle: HandleStyle
    /// Run-local opening rectangle: `x` along the run from its left end (as seen facing it), `y` from the floor.
    let x: Float
    let y: Float
    let width: Float
    let height: Float
    /// Maximum door swing in degrees (doors next to an inside corner stop short of the neighbouring run).
    var openAngle: Float = 105

    var isDrawer: Bool {
        if case .drawer = kind { return true }
        return false
    }

    var centerX: Float { x + width / 2 }
    var centerY: Float { y + height / 2 }

    var locationName: String { wall.title }
}

nonisolated struct RunSpec: Sendable {
    let wall: WardrobeWall
    let length: Float
    /// Thickness of the finished end panel at local x = 0 and at x = length.
    let leftEnd: Float
    let rightEnd: Float
    let compartments: [CompartmentSpec]
}

nonisolated enum WardrobeLayout {
    // MARK: Section
    static let plinthHeight: Float = 0.09
    static let facesTop: Float = 2.46
    static let crownTop: Float = 2.56
    static let ceilingHeight: Float = 2.72
    static let depth: Float = 0.60
    static let frontThickness: Float = 0.022
    static let panelThickness: Float = 0.018
    /// Half of the gap between neighbouring fronts.
    static let reveal: Float = 0.0025

    // MARK: Plan
    static let backRunLength: Float = 3.2
    static let sideRunLength: Float = 3.0
    static let backRunFrontZ: Float = -1.8
    static let sideRunFrontX: Float = 1.6
    static let sideRunNearZ: Float = 1.2
    static let wallX: Float = 2.22
    static let backWallZ: Float = -2.42
    static let frontWallZ: Float = 3.4

    static let runs: [RunSpec] = [backRun, leftRun, rightRun]
    static let all: [CompartmentSpec] = runs.flatMap(\.compartments)

    private static let index: [String: CompartmentSpec] = Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) })

    static func compartment(_ id: String) -> CompartmentSpec? { index[id] }

    static func compartments(in category: ClothingCategory) -> [CompartmentSpec] {
        all.filter { $0.category == category }
    }

    /// Where pieces added from the main screen go by default.
    static func primary(for category: ClothingCategory) -> CompartmentSpec {
        let id: String = switch category {
        case .hats: "back.c2.d4"
        case .tops: "back.c1.upper"
        case .outerwear: "left.c1"
        case .pants: "back.c1.lower"
        case .shoes: "back.c3.d1"
        case .accessories: "back.c2.d2"
        }
        return index[id] ?? all[0]
    }

    /// Local → world transform of a run. Local +z is the outward normal of the fronts.
    static func runTransform(_ wall: WardrobeWall) -> simd_float4x4 {
        switch wall {
        case .back:
            return translation([-sideRunFrontX, 0, backRunFrontZ])
        case .left:
            return translation([-sideRunFrontX, 0, sideRunNearZ]) * rotationY(.pi / 2)
        case .right:
            return translation([sideRunFrontX, 0, backRunFrontZ]) * rotationY(-.pi / 2)
        }
    }

    // MARK: - Back wall

    private static var backRun: RunSpec {
        let c1: (Float, Float) = (0.05, 0.66), c2: (Float, Float) = (0.66, 1.60)
        let c3: (Float, Float) = (1.60, 2.54), c4: (Float, Float) = (2.54, 3.15)
        let split: Float = 1.27
        var list: [CompartmentSpec] = []
        func add(_ id: String, _ title: String, _ category: ClothingCategory, _ kind: FrontKind, _ interior: InteriorStyle,
                 _ handle: HandleStyle, _ col: (Float, Float), _ y0: Float, _ y1: Float, angle: Float = 105) {
            list.append(CompartmentSpec(id: id, wall: .back, title: title, category: category, kind: kind,
                                        interior: interior, handle: handle, x: col.0, y: y0,
                                        width: col.1 - col.0, height: y1 - y0, openAngle: angle))
        }
        let base = plinthHeight, top = facesTop
        add("back.c1.lower", "Trouser Cabinet", .pants, .door(.left), .hanging, .knob(anchor: 0.62), c1, base, split, angle: 94)
        add("back.c1.upper", "Shirt Cabinet", .tops, .door(.left), .hanging, .knob(anchor: 0.12), c1, split, top, angle: 94)

        add("back.c2.d1", "Denim Drawer", .pants, .drawer, .drawer, .bar, c2, base, 0.66)
        add("back.c2.d2", "Jewelry Drawer", .accessories, .drawer, .velvetGrid, .bar, c2, 0.66, 0.96)
        add("back.c2.d3", "Knitwear Drawer", .tops, .drawer, .drawer, .bar, c2, 1.80, 2.14)
        add("back.c2.d4", "Hat Drawer", .hats, .drawer, .drawer, .bar, c2, 2.14, top)

        add("back.c3.d1", "Sneaker Drawer", .shoes, .drawer, .shoeTray, .bar, c3, base, 0.66)
        add("back.c3.d2", "Watch & Eyewear Drawer", .accessories, .drawer, .velvetGrid, .bar, c3, 0.66, 0.96)
        add("back.c3.d3", "T-Shirt Drawer", .tops, .drawer, .drawer, .bar, c3, 1.80, 2.14)
        add("back.c3.d4", "Cap Drawer", .hats, .drawer, .drawer, .bar, c3, 2.14, top)

        add("back.vitrine", "Handbag Vitrine", .accessories, .doubleDoor, .shelves, .knob(anchor: 0.14), (c2.0, c3.1), 0.96, 1.80)

        add("back.c4.lower", "Tailoring Cabinet", .pants, .door(.right), .hanging, .knob(anchor: 0.62), c4, base, split, angle: 94)
        add("back.c4.upper", "Jacket Cabinet", .outerwear, .door(.right), .hanging, .knob(anchor: 0.12), c4, split, top, angle: 94)
        return RunSpec(wall: .back, length: backRunLength, leftEnd: 0.05, rightEnd: 0.05, compartments: list)
    }

    // MARK: - Side wings (mirror images of each other)

    private static var leftRun: RunSpec {
        // Local x = 0 at the entrance, x = 3.0 at the back corner.
        var list: [CompartmentSpec] = []
        func add(_ id: String, _ title: String, _ category: ClothingCategory, _ kind: FrontKind, _ interior: InteriorStyle,
                 _ x0: Float, _ x1: Float, _ y0: Float, _ y1: Float, angle: Float = 105) {
            list.append(CompartmentSpec(id: id, wall: .left, title: title, category: category, kind: kind,
                                        interior: interior, handle: .wingDefault(kind: kind, y0: y0, y1: y1), x: x0, y: y0,
                                        width: x1 - x0, height: y1 - y0, openAngle: angle))
        }
        let base = plinthHeight, top = facesTop
        add("left.c1", "Coat Closet", .outerwear, .door(.left), .hanging, 0.03, 0.52, base, top)
        let drawerH = (top - base) / 8
        for i in 0..<8 {
            let y1 = top - Float(i) * drawerH
            add("left.c2.d\(i + 1)", "Shoe Drawer \(i + 1)", .shoes, .drawer, .shoeTray, 0.52, 1.12, y1 - drawerH, y1)
        }
        add("left.c3.door", "Outerwear Wardrobe", .outerwear, .doubleDoor, .hanging, 1.12, 2.18, 0.72, top)
        add("left.c3.d2", "Scarf Drawer", .accessories, .drawer, .drawer, 1.12, 2.18, 0.40, 0.72)
        add("left.c3.d1", "Belt Drawer", .accessories, .drawer, .drawer, 1.12, 2.18, base, 0.40)
        let boxTop = top, boxBottom: Float = 1.275
        let boxH = (boxTop - boxBottom) / 4
        for i in 0..<4 {
            let y1 = boxTop - Float(i) * boxH
            add("left.c4.d\(i + 1)", "Hat Box \(i + 1)", .hats, .drawer, .drawer, 2.18, 2.95, y1 - boxH, y1)
        }
        add("left.c4.door", "Boot Cabinet", .shoes, .door(.right), .shelves, 2.18, 2.95, base, boxBottom, angle: 94)
        return RunSpec(wall: .left, length: sideRunLength, leftEnd: 0.03, rightEnd: 0.05, compartments: list)
    }

    private static var rightRun: RunSpec {
        // Local x = 0 at the back corner, x = 3.0 at the entrance.
        var list: [CompartmentSpec] = []
        func add(_ id: String, _ title: String, _ category: ClothingCategory, _ kind: FrontKind, _ interior: InteriorStyle,
                 _ x0: Float, _ x1: Float, _ y0: Float, _ y1: Float, angle: Float = 105) {
            list.append(CompartmentSpec(id: id, wall: .right, title: title, category: category, kind: kind,
                                        interior: interior, handle: .wingDefault(kind: kind, y0: y0, y1: y1), x: x0, y: y0,
                                        width: x1 - x0, height: y1 - y0, openAngle: angle))
        }
        let base = plinthHeight, top = facesTop
        let boxTop = top, boxBottom: Float = 1.275
        let boxH = (boxTop - boxBottom) / 4
        for i in 0..<4 {
            let y1 = boxTop - Float(i) * boxH
            add("right.c4.d\(i + 1)", "Jewelry Box \(i + 1)", .accessories, .drawer, .velvetGrid, 0.05, 0.82, y1 - boxH, y1)
        }
        add("right.c4.door", "Bag Cabinet", .accessories, .door(.left), .shelves, 0.05, 0.82, base, boxBottom, angle: 94)
        add("right.c3.door", "Shirt Wardrobe", .tops, .doubleDoor, .hanging, 0.82, 1.88, 0.72, top)
        add("right.c3.d2", "Trouser Drawer", .pants, .drawer, .drawer, 0.82, 1.88, 0.40, 0.72)
        add("right.c3.d1", "Shorts Drawer", .pants, .drawer, .drawer, 0.82, 1.88, base, 0.40)
        let drawerH = (top - base) / 8
        for i in 0..<8 {
            let y1 = top - Float(i) * drawerH
            add("right.c2.d\(i + 1)", "Knit Drawer \(i + 1)", .tops, .drawer, .drawer, 1.88, 2.48, y1 - drawerH, y1)
        }
        add("right.c1", "Long Coat Closet", .outerwear, .door(.right), .hanging, 2.48, 2.97, base, top)
        return RunSpec(wall: .right, length: sideRunLength, leftEnd: 0.05, rightEnd: 0.03, compartments: list)
    }
}

// MARK: - simd helpers

nonisolated func translation(_ t: SIMD3<Float>) -> simd_float4x4 {
    var m = matrix_identity_float4x4
    m.columns.3 = SIMD4<Float>(t.x, t.y, t.z, 1)
    return m
}

nonisolated func rotationY(_ angle: Float) -> simd_float4x4 {
    simd_float4x4(simd_quatf(angle: angle, axis: [0, 1, 0]))
}

nonisolated func rotationX(_ angle: Float) -> simd_float4x4 {
    simd_float4x4(simd_quatf(angle: angle, axis: [1, 0, 0]))
}

nonisolated func rotationZ(_ angle: Float) -> simd_float4x4 {
    simd_float4x4(simd_quatf(angle: angle, axis: [0, 0, 1]))
}

extension simd_float4x4 {
    nonisolated func transformPoint(_ p: SIMD3<Float>) -> SIMD3<Float> {
        let r = self * SIMD4<Float>(p.x, p.y, p.z, 1)
        return SIMD3<Float>(r.x, r.y, r.z)
    }

    nonisolated func transformDirection(_ d: SIMD3<Float>) -> SIMD3<Float> {
        let r = self * SIMD4<Float>(d.x, d.y, d.z, 0)
        return SIMD3<Float>(r.x, r.y, r.z)
    }
}
