import Foundation
import RealityKit
import simd

/// Builds a run of built-in cabinetry (carcass, shaker fronts, brass hardware, drawer boxes and
/// interiors) from a `RunSpec`. Static parts are merged into a few meshes; each door or drawer is
/// its own entity with a correctly placed pivot so it can open physically.
@MainActor
struct CabinetBuilder {
    let materials: SceneMaterials

    struct Output {
        let entity: Entity
        let nodes: [CompartmentNode]
    }

    private enum Hardware {
        case knob(SIMD2<Float>)
        case bar(center: SIMD2<Float>, length: Float)
        case verticalBar(center: SIMD2<Float>, length: Float)
    }

    /// Door hardware for a leaf of width `leafWidth` whose free (handle) edge is on `freeEdge`.
    private func doorHardware(_ spec: CompartmentSpec, leafWidth: Float, frontHeight fh: Float,
                              freeEdgeIsRight: Bool, inset: Float) -> [Hardware] {
        let x = freeEdgeIsRight ? leafWidth - inset : inset
        switch spec.handle {
        case .knob(let anchor):
            return [.knob([x, max(0.06, min(fh - 0.06, fh * anchor))])]
        case .verticalBar(let centerY, let length):
            // Front-local height: the front starts one reveal above the opening's bottom edge.
            let local = centerY - spec.y - L.reveal
            let y = max(length / 2 + 0.06, min(fh - length / 2 - 0.06, local))
            return [.verticalBar(center: [x, y], length: length)]
        case .bar, .none:
            return []
        }
    }

    private typealias L = WardrobeLayout

    func build(run: RunSpec) -> Output {
        let runEntity = Entity()
        runEntity.name = "run.\(run.wall.rawValue)"
        let runMatrix = L.runTransform(run.wall)
        runEntity.transform = Transform(matrix: runMatrix)

        var carcass = MeshBuilder()
        var cavity = MeshBuilder()
        var linen = MeshBuilder()
        var dark = MeshBuilder()
        var plaster = MeshBuilder()
        var occlusion = MeshBuilder()
        var floorContact = MeshBuilder()
        var crownLED = MeshBuilder()

        let D = L.depth, T = L.frontThickness, P = L.panelThickness
        let length = run.length
        let vertical = UVMapping(scale: 0.9, grain: .y)
        let horizontal = UVMapping(scale: 0.9, grain: .x)

        // Finished end panels run from the floor to the cornice.
        carcass.box(min: [0, 0, -D], max: [run.leftEnd, L.crownTop, 0.004], bevel: 0.003, uv: vertical)
        carcass.box(min: [length - run.rightEnd, 0, -D], max: [length, L.crownTop, 0.004], bevel: 0.003,
                    uv: UVMapping(scale: 0.9, grain: .y, offset: [0.4, 0.2]))
        // Recessed plinth.
        dark.box(min: [run.leftEnd, 0, -D + 0.02], max: [length - run.rightEnd, L.plinthHeight, -0.045],
                 bevel: 0.002, uv: horizontal)
        // Two-step cornice.
        carcass.box(min: [0, L.facesTop, -D], max: [length, L.crownTop - 0.022, 0.010], bevel: 0.003,
                    uv: UVMapping(scale: 0.9, grain: .x, offset: [0.13, 0.4]))
        carcass.box(min: [0, L.crownTop - 0.022, -D], max: [length, L.crownTop, 0.024], bevel: 0.004,
                    uv: UVMapping(scale: 0.9, grain: .x, offset: [0.31, 0.7]))
        // Warm LED line recessed under the cornice.
        crownLED.box(min: [run.leftEnd + 0.02, L.facesTop - 0.0035, -0.026],
                     max: [length - run.rightEnd - 0.02, L.facesTop + 0.0005, -0.014], bevel: 0)
        // Plaster soffit up to the ceiling, with a shadow gap behind the cornice cap.
        plaster.box(min: [-0.002, L.crownTop, -D], max: [length + 0.002, L.ceilingHeight + 0.003, -0.012],
                    bevel: 0, uv: UVMapping(scale: 2.0, grain: .y))
        // Soft contact shadow on the floor along the plinth.
        floorContact.quad([[0, 0.0015, -0.045], [length, 0.0015, -0.045], [length, 0.0015, 0.32], [0, 0.0015, 0.32]],
                          uv: [[0, 1], [1, 1], [1, 0], [0, 0]], normal: [0, 1, 0], tangent: [1, 0, 0], bitangent: [0, 0, -1])

        var nodes: [CompartmentNode] = []
        for (index, spec) in run.compartments.enumerated() {
            let x0 = spec.x, x1 = spec.x + spec.width, y0 = spec.y, y1 = spec.y + spec.height
            let half = P / 2
            let zBack = -D + 0.012, zFront = -T - 0.001
            // Each compartment contributes half-thickness walls; neighbours combine into full panels.
            cavity.box(min: [x0, y0, zBack], max: [x0 + half, y1, zFront], bevel: 0.001, uv: vertical)
            cavity.box(min: [x1 - half, y0, zBack], max: [x1, y1, zFront], bevel: 0.001, uv: vertical)
            cavity.box(min: [x0, y0, zBack], max: [x1, y0 + half, zFront], bevel: 0.001, uv: horizontal)
            cavity.box(min: [x0, y1 - half, zBack], max: [x1, y1, zFront], bevel: 0.001, uv: horizontal)
            linen.plane(center: [(x0 + x1) / 2, (y0 + y1) / 2, -D + 0.012], size: [spec.width, spec.height],
                        normal: .z, uv: UVMapping(scale: 0.32, grain: .y, offset: [Float(index) * 0.13, 0]))
            if !spec.isDrawer {
                let ix0 = x0 + half, ix1 = x1 - half, iy0 = y0 + half, iy1 = y1 - half
                occlusion.quad([[ix0, iy0, -D + 0.0135], [ix1, iy0, -D + 0.0135], [ix1, iy1, -D + 0.0135], [ix0, iy1, -D + 0.0135]],
                               uv: [[0, 1], [1, 1], [1, 0], [0, 0]], normal: [0, 0, 1], tangent: [1, 0, 0], bitangent: [0, -1, 0])
            }
            let node = buildCompartment(spec, index: index, runMatrix: runMatrix)
            runEntity.addChild(node.root)
            nodes.append(node)
        }

        let parts: [(MeshBuilder, any Material, String)] = [
            (carcass, materials.walnut, "carcass"),
            (cavity, materials.walnutInterior, "cavities"),
            (linen, materials.linen, "linen"),
            (dark, materials.walnutDark, "plinth"),
            (plaster, materials.wall, "soffit"),
            (occlusion, materials.aoCavity, "occlusion"),
            (floorContact, materials.aoStrip, "contact"),
            (crownLED, materials.led, "cornice-led")
        ]
        for (builder, material, name) in parts {
            if let entity = builder.makeEntity(name: "\(run.wall.rawValue).\(name)", material: material) {
                runEntity.addChild(entity)
            }
        }
        return Output(entity: runEntity, nodes: nodes)
    }

    // MARK: - Compartments

    private func buildCompartment(_ spec: CompartmentSpec, index: Int, runMatrix: simd_float4x4) -> CompartmentNode {
        let root = Entity()
        root.name = spec.id
        root.position = [spec.x, spec.y, 0]

        let w = spec.width, h = spec.height, r = L.reveal, T = L.frontThickness
        let fw = w - 2 * r, fh = h - 2 * r
        let seed = SIMD2<Float>(fract(Float(index) * 0.618 + spec.x * 0.37), fract(Float(index) * 0.414 + spec.y * 0.29))
        var pivots: [(entity: Entity, sign: Float)] = []
        var slider: Entity?
        let contentAnchor = Entity()
        contentAnchor.name = "\(spec.id).content"
        var led: Entity?

        switch spec.kind {
        case .door(let hinge):
            let hardware = doorHardware(spec, leafWidth: fw, frontHeight: fh, freeEdgeIsRight: hinge == .left, inset: 0.045)
            let front = makeFront(width: fw, height: fh, grain: .y, uvOffset: seed, hardware: hardware, spec: spec)
            let pivot = Entity()
            pivot.name = "\(spec.id).hinge"
            pivot.position = hinge == .left ? [r, h / 2, 0] : [w - r, h / 2, 0]
            front.position = hinge == .left ? [0, -fh / 2, 0] : [-fw, -fh / 2, 0]
            pivot.addChild(front)
            root.addChild(pivot)
            pivots = [(pivot, hinge == .left ? -1 : 1)]

        case .doubleDoor:
            let leafWidth = (fw - 2 * r) / 2
            for (i, side) in [HingeSide.left, .right].enumerated() {
                // Pulls sit either side of the meeting stiles.
                let hardware = doorHardware(spec, leafWidth: leafWidth, frontHeight: fh,
                                            freeEdgeIsRight: side == .left, inset: 0.04)
                let front = makeFront(width: leafWidth, height: fh, grain: .y,
                                      uvOffset: seed + SIMD2(Float(i) * 0.37, 0.11), hardware: hardware, spec: spec)
                let pivot = Entity()
                pivot.name = "\(spec.id).hinge.\(i)"
                pivot.position = side == .left ? [r, h / 2, 0] : [w - r, h / 2, 0]
                front.position = side == .left ? [0, -fh / 2, 0] : [-leafWidth, -fh / 2, 0]
                pivot.addChild(front)
                root.addChild(pivot)
                pivots.append((pivot, side == .left ? -1 : 1))
            }

        case .drawer:
            let body = Entity()
            body.name = "\(spec.id).drawer"
            var hardware: [Hardware] = []
            if case .bar = spec.handle {
                let length = min(0.22, max(0.11, fw * 0.2))
                let y = fh > 0.45 ? fh * 0.66 : fh / 2
                hardware.append(.bar(center: [fw / 2, y], length: length))
            }
            let front = makeFront(width: fw, height: fh, grain: .x, uvOffset: seed, hardware: hardware, spec: spec)
            front.position = [r, r, 0]
            body.addChild(front)
            if let box = makeDrawerBox(spec) { body.addChild(box) }
            body.addChild(contentAnchor)
            root.addChild(body)
            slider = body
        }

        if !spec.isDrawer {
            let interior = makeCavityInterior(spec)
            root.addChild(interior.entity)
            led = interior.led
            root.addChild(contentAnchor)
        }

        _ = T
        return CompartmentNode(spec: spec, root: root, pivots: pivots, slider: slider, contentAnchor: contentAnchor,
                               led: led, runTransform: runMatrix,
                               slideDistance: spec.y + spec.height > 1.9 ? 0.34 : 0.40)
    }

    // MARK: Fronts

    private func makeFront(width fw: Float, height fh: Float, grain: MeshAxis, uvOffset: SIMD2<Float>,
                           hardware: [Hardware], spec: CompartmentSpec) -> ModelEntity {
        var builder = MeshBuilder()
        let T = L.frontThickness
        if fw >= 0.28 && fh >= 0.26 {
            // Slim shaker: stiles & rails with a recessed centre panel.
            let stile = min(0.062, fw * 0.16), rail = min(0.062, fh * 0.16)
            builder.box(min: [0, 0, -T], max: [stile, fh, 0], bevel: 0.0022,
                        uv: UVMapping(scale: 0.9, grain: .y, offset: uvOffset))
            builder.box(min: [fw - stile, 0, -T], max: [fw, fh, 0], bevel: 0.0022,
                        uv: UVMapping(scale: 0.9, grain: .y, offset: uvOffset + [0.21, 0.05]))
            builder.box(min: [stile, 0, -T], max: [fw - stile, rail, 0], bevel: 0.0022,
                        uv: UVMapping(scale: 0.9, grain: .x, offset: uvOffset + [0.1, 0.33]))
            builder.box(min: [stile, fh - rail, -T], max: [fw - stile, fh, 0], bevel: 0.0022,
                        uv: UVMapping(scale: 0.9, grain: .x, offset: uvOffset + [0.45, 0.12]))
            builder.box(min: [stile - 0.002, rail - 0.002, -T], max: [fw - stile + 0.002, fh - rail + 0.002, -0.0065],
                        bevel: 0.004, uv: UVMapping(scale: 0.9, grain: grain, offset: uvOffset + [0.6, 0.27]))
        } else {
            builder.box(min: [0, 0, -T], max: [fw, fh, 0], bevel: 0.003,
                        uv: UVMapping(scale: 0.9, grain: grain, offset: uvOffset))
        }
        let front = builder.makeEntity(name: "\(spec.id).front", material: materials.walnut) ?? ModelEntity()
        front.components.set(CompartmentComponent(compartmentID: spec.id))
        // Padded so the 5 mm reveals between neighbouring fronts never swallow a tap.
        front.makeTappable(boxSize: [fw + 0.012, fh + 0.012, T + 0.012], center: [fw / 2, fh / 2, -T / 2])

        var brass = MeshBuilder()
        for item in hardware {
            switch item {
            case .knob(let p): Self.addKnob(&brass, at: [p.x, p.y, 0])
            case .bar(let center, let length):
                Self.addBarPull(&brass, center: [center.x, center.y, 0], length: length, axis: [1, 0, 0])
            case .verticalBar(let center, let length):
                Self.addBarPull(&brass, center: [center.x, center.y, 0], length: length, axis: [0, 1, 0], radius: 0.0068)
            }
        }
        if let hardwareEntity = brass.makeEntity(name: "\(spec.id).hardware", material: materials.brass) {
            front.addChild(hardwareEntity)
            // The handle is part of the front: tapping it opens the compartment like the panel does
            // (the CompartmentComponent is found on the front, its ancestor).
            let bounds = hardwareEntity.visualBounds(relativeTo: front)
            hardwareEntity.makeTappable(boxSize: bounds.extents + [0.02, 0.02, 0.01], center: bounds.center)
        }
        return front
    }

    /// Thin turned rosette the hardware is screwed through, so it reads as fixed to the wood.
    static func addRosette(_ builder: inout MeshBuilder, at p: SIMD3<Float>, radius: Float) {
        let profile: [SIMD2<Float>] = [
            [0, 0], [radius, 0], [radius * 1.02, 0.0010], [radius * 0.93, 0.0026], [radius * 0.55, 0.0034], [0, 0.0036]
        ]
        builder.lathe(profile: profile, segments: 24, uvScale: 0.05, transform: translation(p) * rotationX(.pi / 2))
    }

    /// Turned brass mushroom knob standing on the front surface (axis +z).
    static func addKnob(_ builder: inout MeshBuilder, at p: SIMD3<Float>, scale: Float = 1) {
        addRosette(&builder, at: p, radius: 0.0165 * scale)
        let profile: [SIMD2<Float>] = [
            [0.0, 0.0], [0.0105, 0.0], [0.0112, 0.0015], [0.0078, 0.0035], [0.0055, 0.0055],
            [0.0058, 0.0135], [0.0095, 0.0185], [0.0150, 0.0235], [0.0168, 0.0268], [0.0162, 0.0298],
            [0.0130, 0.0328], [0.0075, 0.0347], [0.0, 0.0354]
        ].map { $0 * scale }
        builder.lathe(profile: profile, segments: 28, uvScale: 0.05, transform: translation(p) * rotationX(.pi / 2))
    }

    /// Slim brass bar pull on two posts, running along `axis` (x for drawers, y for tall doors).
    static func addBarPull(_ builder: inout MeshBuilder, center p: SIMD3<Float>, length: Float,
                           axis: SIMD3<Float> = [1, 0, 0], radius: Float = 0.0062) {
        let half = length / 2
        let stand: Float = 0.028
        for s: Float in [-1, 1] {
            let base = p + axis * (s * half)
            addRosette(&builder, at: base, radius: 0.0098)
            builder.cylinder(from: base, to: base + [0, 0, stand], radius: 0.0048, segments: 16)
        }
        let overhang: Float = 0.012
        builder.cylinder(from: p + axis * (-half - overhang) + [0, 0, stand],
                         to: p + axis * (half + overhang) + [0, 0, stand], radius: radius, segments: 20)
    }

    // MARK: Drawer boxes

    private func makeDrawerBox(_ spec: CompartmentSpec) -> Entity? {
        let w = spec.width, h = spec.height, T = L.frontThickness
        let x0: Float = 0.028, x1 = w - 0.028
        let y0: Float = 0.03
        let y1 = y0 + min(h - 0.085, 0.30)
        let z1 = -T - 0.002, z0 = -T - 0.46
        let t: Float = 0.012
        var walls = MeshBuilder()
        let sideUV = UVMapping(scale: 0.9, grain: .z, offset: [spec.x, spec.y])
        walls.box(min: [x0, y0, z0], max: [x0 + t, y1, z1], bevel: 0.002, uv: sideUV)
        walls.box(min: [x1 - t, y0, z0], max: [x1, y1, z1], bevel: 0.002, uv: sideUV)
        walls.box(min: [x0 + t, y0, z0], max: [x1 - t, y1, z0 + t], bevel: 0.002, uv: UVMapping(scale: 0.9, grain: .x))
        walls.box(min: [x0 + t, y0, z0 + t], max: [x1 - t, y0 + 0.008, z1], bevel: 0.001, uv: UVMapping(scale: 0.9, grain: .x))

        let container = Entity()
        container.name = "\(spec.id).box"
        if let entity = walls.makeEntity(name: "\(spec.id).walls", material: materials.walnutInterior) {
            container.addChild(entity)
        }

        var liner = MeshBuilder()
        let linerY = y0 + 0.0085
        liner.plane(center: [(x0 + x1) / 2, linerY, (z0 + t + z1) / 2], size: [x1 - x0 - 2 * t, z1 - z0 - t],
                    normal: .y, uv: UVMapping(scale: 0.28, grain: .z))
        let linerMaterial: any Material = (spec.interior == .drawer) ? materials.linen : materials.velvet
        if let entity = liner.makeEntity(name: "\(spec.id).liner", material: linerMaterial) {
            container.addChild(entity)
        }

        var extras = MeshBuilder()
        var brass = MeshBuilder()
        switch spec.interior {
        case .velvetGrid:
            let innerX0 = x0 + t, innerX1 = x1 - t, innerZ0 = z0 + t, innerZ1 = z1
            let columns = max(2, Int((innerX1 - innerX0) / 0.13))
            let rows = max(2, Int((innerZ1 - innerZ0) / 0.13))
            let dividerH: Float = min(0.034, y1 - linerY - 0.01)
            for c in 1..<columns {
                let x = innerX0 + (innerX1 - innerX0) * Float(c) / Float(columns)
                extras.box(min: [x - 0.003, linerY, innerZ0], max: [x + 0.003, linerY + dividerH, innerZ1], bevel: 0.001,
                           uv: UVMapping(scale: 0.9, grain: .z))
            }
            for rIndex in 1..<rows {
                let z = innerZ0 + (innerZ1 - innerZ0) * Float(rIndex) / Float(rows)
                extras.box(min: [innerX0, linerY, z - 0.003], max: [innerX1, linerY + dividerH, z + 0.003], bevel: 0.001,
                           uv: UVMapping(scale: 0.9, grain: .x))
            }
        case .shoeTray:
            let z = z1 - 0.045
            let y = linerY + 0.07
            for x in [x0 + t + 0.02, x1 - t - 0.02] {
                brass.cylinder(from: [x, linerY, z], to: [x, y, z], radius: 0.004, segments: 12)
            }
            brass.cylinder(from: [x0 + t + 0.01, y, z], to: [x1 - t - 0.01, y, z], radius: 0.005, segments: 16)
        default:
            break
        }
        if let entity = extras.makeEntity(name: "\(spec.id).dividers", material: materials.walnutInterior) {
            container.addChild(entity)
        }
        if let entity = brass.makeEntity(name: "\(spec.id).fence", material: materials.brass) {
            container.addChild(entity)
        }
        return container
    }

    // MARK: Cavity interiors (doors)

    private func makeCavityInterior(_ spec: CompartmentSpec) -> (entity: Entity, led: Entity?) {
        let container = Entity()
        container.name = "\(spec.id).interior"
        let w = spec.width, h = spec.height, D = L.depth, T = L.frontThickness, P = L.panelThickness
        let cx0 = P / 2 + 0.001, cx1 = w - P / 2 - 0.001, cy1 = h - P / 2
        var brass = MeshBuilder()
        var wood = MeshBuilder()

        switch spec.interior {
        case .hanging:
            let railY = InteriorGeometry.railHeight(for: spec)
            let z = -D / 2 + 0.02
            brass.cylinder(from: [cx0, railY, z], to: [cx1, railY, z], radius: 0.0105, segments: 20)
            for x in [cx0, cx1 - 0.008] {
                brass.box(min: [x, railY - 0.016, z - 0.016], max: [x + 0.008, cy1, z + 0.016], bevel: 0.001)
            }
        case .shelves:
            for level in InteriorGeometry.shelfLevels(for: spec) where level > 0.05 {
                wood.box(min: [cx0, level - 0.011, -D + 0.013], max: [cx1, level + 0.011, -T - 0.02], bevel: 0.002,
                         uv: UVMapping(scale: 0.9, grain: .x, offset: [spec.x, level]))
            }
        default:
            break
        }

        if let entity = brass.makeEntity(name: "\(spec.id).rail", material: materials.brass) { container.addChild(entity) }
        if let entity = wood.makeEntity(name: "\(spec.id).shelves", material: materials.walnutInterior) { container.addChild(entity) }

        var ledBuilder = MeshBuilder()
        ledBuilder.box(min: [cx0 + 0.02, cy1 - 0.006, -T - 0.036], max: [cx1 - 0.02, cy1 - 0.0005, -T - 0.022], bevel: 0)
        let led = ledBuilder.makeEntity(name: "\(spec.id).led", material: materials.led)
        if let led {
            led.components.set(OpacityComponent(opacity: 0))
            container.addChild(led)
        }
        return (container, led)
    }
}

/// Shared interior measurements so construction and item placement agree.
nonisolated enum InteriorGeometry {
    static func railHeight(for spec: CompartmentSpec) -> Float {
        spec.height - WardrobeLayout.panelThickness / 2 - 0.07
    }

    /// Heights (compartment-local) of the surfaces items can stand on: the cavity floor plus shelves.
    static func shelfLevels(for spec: CompartmentSpec) -> [Float] {
        let floor = WardrobeLayout.panelThickness / 2
        if spec.height > 1.0 { return [floor, spec.height / 3, spec.height * 2 / 3] }
        if spec.height > 0.55 { return [floor, spec.height / 2] }
        return [floor]
    }

    /// Drawer liner height and usable rectangle (compartment-local, drawer closed).
    static func drawerFloor(for spec: CompartmentSpec) -> (y: Float, x0: Float, x1: Float, z0: Float, z1: Float) {
        let T = WardrobeLayout.frontThickness
        let t: Float = 0.012
        return (0.03 + 0.0095, 0.028 + t, spec.width - 0.028 - t, -T - 0.46 + t, -T - 0.002)
    }
}

nonisolated func fract(_ x: Float) -> Float { x - x.rounded(.down) }
