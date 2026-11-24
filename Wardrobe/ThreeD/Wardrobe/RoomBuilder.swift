import RealityKit
import UIKit
import simd

/// The architectural shell around the cabinetry: oak floor, plaster walls and ceiling, the large
/// round ceiling light from the reference, the tufted ottoman, and the lighting rig.
@MainActor
struct RoomBuilder {
    let materials: SceneMaterials

    struct Lights {
        let main: SpotLight
        let fill: PointLight
        let interior: PointLight
    }

    private typealias L = WardrobeLayout

    static let ceilingLightCenter: SIMD3<Float> = [0, WardrobeLayout.ceilingHeight, -0.25]
    static let ceilingLightRadius: Float = 0.68
    static let benchCenter: SIMD3<Float> = [0, 0, -0.05]

    func buildShell() -> Entity {
        let room = Entity()
        room.name = "room"
        let x0 = -L.wallX, x1 = L.wallX, z0 = L.backWallZ, z1 = L.frontWallZ, ceiling = L.ceilingHeight

        var floor = MeshBuilder()
        floor.plane(center: [0, 0, (z0 + z1) / 2], size: [x1 - x0, z1 - z0], normal: .y,
                    uv: UVMapping(scale: 2.4, grain: .z, offset: [0.37, 0.12]))
        room.addChild(floor.makeEntity(name: "floor", material: materials.floor)!)

        var walls = MeshBuilder()
        walls.plane(center: [x0, ceiling / 2, (z0 + z1) / 2], size: [z1 - z0, ceiling], normal: .x,
                    uv: UVMapping(scale: 2.0, grain: .y))
        walls.plane(center: [x1, ceiling / 2, (z0 + z1) / 2], size: [z1 - z0, ceiling], normal: .x, flip: true,
                    uv: UVMapping(scale: 2.0, grain: .y, offset: [0.5, 0]))
        walls.plane(center: [0, ceiling / 2, z0], size: [x1 - x0, ceiling], normal: .z,
                    uv: UVMapping(scale: 2.0, grain: .y))
        walls.plane(center: [0, ceiling / 2, z1], size: [x1 - x0, ceiling], normal: .z, flip: true,
                    uv: UVMapping(scale: 2.0, grain: .y, offset: [0.3, 0]))
        room.addChild(walls.makeEntity(name: "walls", material: materials.wall)!)

        var ceilingMesh = MeshBuilder()
        ceilingMesh.plane(center: [0, ceiling, (z0 + z1) / 2], size: [x1 - x0, z1 - z0], normal: .y, flip: true,
                          uv: UVMapping(scale: 2.5, grain: .z))
        room.addChild(ceilingMesh.makeEntity(name: "ceiling", material: materials.ceiling)!)

        // Walnut skirting along the open entry walls.
        var skirting = MeshBuilder()
        for side: Float in [-1, 1] {
            let x = side * L.wallX
            skirting.box(min: [min(x, x - side * 0.016), 0, L.sideRunNearZ], max: [max(x, x - side * 0.016), 0.09, z1],
                         bevel: 0.002, uv: UVMapping(scale: 0.9, grain: .z))
        }
        skirting.box(min: [x0, 0, z1 - 0.016], max: [x1, 0.09, z1], bevel: 0.002, uv: UVMapping(scale: 0.9, grain: .x))
        room.addChild(skirting.makeEntity(name: "skirting", material: materials.walnutDark)!)

        room.addChild(makeCeilingLight())
        room.addChild(makeOttoman())
        return room
    }

    // MARK: Ceiling light

    private func makeCeilingLight() -> Entity {
        let group = Entity()
        group.name = "ceiling-light"
        let c = Self.ceilingLightCenter
        let radius = Self.ceilingLightRadius

        // Diffuser disc, recessed a few millimetres into the ceiling.
        var disc = MeshBuilder()
        // A (0,0)→(r,0) profile yields a downward-facing disc.
        disc.lathe(profile: [[0, 0], [radius, 0]], segments: 72, uvScale: 1,
                   transform: translation([c.x, c.y - 0.006, c.z]))
        group.addChild(disc.makeEntity(name: "diffuser", material: materials.lightDisc)!)

        // Slim brass trim ring.
        var trim = MeshBuilder()
        let profile: [SIMD2<Float>] = [[radius + 0.035, 0], [radius + 0.034, 0.006], [radius + 0.018, 0.012],
                                       [radius + 0.002, 0.012], [radius - 0.004, 0.004], [radius - 0.004, 0.0]]
        trim.lathe(profile: profile, segments: 96, uvScale: 0.1,
                   transform: translation([c.x, c.y - 0.0005, c.z]) * rotationX(.pi))
        group.addChild(trim.makeEntity(name: "trim", material: materials.brass)!)

        // Warm halo washing the ceiling plaster around it.
        var halo = MeshBuilder()
        let haloSize = radius * 3.6
        halo.quad([[c.x - haloSize / 2, c.y - 0.002, c.z - haloSize / 2], [c.x + haloSize / 2, c.y - 0.002, c.z - haloSize / 2],
                   [c.x + haloSize / 2, c.y - 0.002, c.z + haloSize / 2], [c.x - haloSize / 2, c.y - 0.002, c.z + haloSize / 2]],
                  uv: [[0, 0], [1, 0], [1, 1], [0, 1]], normal: [0, -1, 0], tangent: [1, 0, 0], bitangent: [0, 0, 1])
        group.addChild(halo.makeEntity(name: "halo", material: materials.halo)!)

        // Pool of light on the floor below.
        var pool = MeshBuilder()
        let poolSize: Float = 3.4
        pool.quad([[c.x - poolSize / 2, 0.002, c.z - poolSize / 2], [c.x + poolSize / 2, 0.002, c.z - poolSize / 2],
                   [c.x + poolSize / 2, 0.002, c.z + poolSize / 2], [c.x - poolSize / 2, 0.002, c.z + poolSize / 2]],
                  uv: [[0, 0], [1, 0], [1, 1], [0, 1]], normal: [0, 1, 0], tangent: [1, 0, 0], bitangent: [0, 0, 1])
        group.addChild(pool.makeEntity(name: "light-pool", material: materials.lightPool)!)
        return group
    }

    // MARK: Ottoman

    private func makeOttoman() -> Entity {
        let group = Entity()
        group.name = "ottoman"
        group.position = Self.benchCenter

        let fabricUV = UVMapping(scale: 0.36, grain: .y, offset: [0.25, 0.25])
        var fabric = MeshBuilder()
        // Upholstered body and the separate deep top cushion (the two layers in the reference).
        fabric.box(min: [-0.66, 0.06, -0.27], max: [0.66, 0.372, 0.27], bevel: 0.022, uv: fabricUV)
        fabric.box(min: [-0.685, 0.38, -0.29], max: [0.685, 0.485, 0.29], bevel: 0.038,
                   uv: UVMapping(scale: 0.36, grain: .z, offset: [0.1, 0.4]))
        group.addChild(fabric.makeEntity(name: "upholstery", material: materials.upholstery)!)

        var base = MeshBuilder()
        base.box(min: [-0.62, 0, -0.235], max: [0.62, 0.062, 0.235], bevel: 0.004, uv: UVMapping(scale: 0.9, grain: .x))
        group.addChild(base.makeEntity(name: "plinth", material: materials.walnutDark)!)

        // Brass piping between body and cushion.
        var piping = MeshBuilder()
        piping.box(min: [-0.664, 0.372, -0.274], max: [0.664, 0.38, 0.274], bevel: 0.003)
        group.addChild(piping.makeEntity(name: "piping", material: materials.brass)!)

        var shadow = MeshBuilder()
        shadow.quad([[-0.95, 0.0025, -0.5], [0.95, 0.0025, -0.5], [0.95, 0.0025, 0.5], [-0.95, 0.0025, 0.5]],
                    uv: [[0, 0], [1, 0], [1, 1], [0, 1]], normal: [0, 1, 0], tangent: [1, 0, 0], bitangent: [0, 0, 1])
        group.addChild(shadow.makeEntity(name: "contact-shadow", material: materials.softShadow)!)

        group.makeTappable(boxSize: [1.4, 0.5, 0.6], center: [0, 0.25, 0])
        return group
    }

    // MARK: Lighting

    func buildLights(into parent: Entity) -> Lights {
        let c = Self.ceilingLightCenter

        let main = SpotLight()
        main.name = "ceiling-spot"
        main.light = SpotLightComponent(color: ScenePalette.warmLight, intensity: 17000,
                                        innerAngleInDegrees: 60, outerAngleInDegrees: 120, attenuationRadius: 10)
        main.shadow = SpotLightComponent.Shadow()
        main.position = [c.x, c.y - 0.05, c.z]
        main.orientation = simd_quatf(angle: -.pi / 2, axis: [1, 0, 0])
        parent.addChild(main)

        let fill = PointLight()
        fill.name = "fill"
        fill.light = PointLightComponent(color: ScenePalette.warmLight, intensity: 7500, attenuationRadius: 8)
        fill.position = [0, 2.3, 2.4]
        parent.addChild(fill)

        // Bounce light: the pale floor reflecting the ceiling light back onto walls and ceiling.
        let bounce = PointLight()
        bounce.name = "bounce"
        bounce.light = PointLightComponent(color: UIColor(red: 1.0, green: 0.92, blue: 0.82, alpha: 1),
                                           intensity: 6000, attenuationRadius: 7)
        bounce.position = [0, 0.7, 0.2]
        parent.addChild(bounce)

        // Two soft lights grazing the side wings.
        for side: Float in [-1, 1] {
            let wing = PointLight()
            wing.name = "wing-\(side)"
            wing.light = PointLightComponent(color: ScenePalette.warmLight, intensity: 3600, attenuationRadius: 4.5)
            wing.position = [side * -0.4, 2.2, -0.2]
            parent.addChild(wing)
        }

        let interior = PointLight()
        interior.name = "compartment-light"
        interior.light = PointLightComponent(color: ScenePalette.ledLight, intensity: 0, attenuationRadius: 1.4)
        parent.addChild(interior)

        return Lights(main: main, fill: fill, interior: interior)
    }
}
