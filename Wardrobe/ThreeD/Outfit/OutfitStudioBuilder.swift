import Foundation
import RealityKit
import UIKit
import simd

/// Geometry of the Outfit Studio: a free-standing walnut armoire (doors swung open, linen-lined,
/// a central hanging bay between hat and shoe shelves, narrow accessory bays on both sides)
/// standing on an oak floor in front of a plaster backdrop.
@MainActor
struct OutfitStudioBuilder {
    let materials: SceneMaterials

    // Cabinet extents (front face at z = 0).
    static let halfWidth: Float = 0.86
    static let depth: Float = 0.56
    static let bodyTop: Float = 2.29
    static let base: Float = 0.07
    static let bayEdge: Float = 0.535

    func buildSet() -> Entity {
        let set = Entity()
        set.name = "studio-set"
        var floor = MeshBuilder()
        floor.plane(center: [0, 0, 1.4], size: [7, 5.4], normal: .y, uv: UVMapping(scale: 2.4, grain: .z, offset: [0.2, 0.6]))
        set.addChild(floor.makeEntity(name: "studio-floor", material: materials.floor)!)

        var wall = MeshBuilder()
        wall.plane(center: [0, 3, -0.64], size: [7, 6], normal: .z, uv: UVMapping(scale: 2.0, grain: .y))
        set.addChild(wall.makeEntity(name: "studio-wall", material: materials.ceiling)!)

        // Walnut skirting along the backdrop.
        var skirting = MeshBuilder()
        skirting.box(min: [-3.5, 0, -0.64], max: [3.5, 0.1, -0.62], bevel: 0.002, uv: UVMapping(scale: 0.9, grain: .x))
        set.addChild(skirting.makeEntity(name: "studio-skirting", material: materials.walnutDark)!)

        var shadow = MeshBuilder()
        shadow.quad([[-1.15, 0.002, -0.72], [1.15, 0.002, -0.72], [1.15, 0.002, 0.3], [-1.15, 0.002, 0.3]],
                    uv: [[0, 0], [1, 0], [1, 1], [0, 1]], normal: [0, 1, 0], tangent: [1, 0, 0], bitangent: [0, 0, 1])
        set.addChild(shadow.makeEntity(name: "studio-contact", material: materials.softShadow)!)

        var wallContact = MeshBuilder()
        wallContact.quad([[-3.5, 0.0015, -0.62], [3.5, 0.0015, -0.62], [3.5, 0.0015, -0.2], [-3.5, 0.0015, -0.2]],
                         uv: [[0, 1], [1, 1], [1, 0], [0, 0]], normal: [0, 1, 0], tangent: [1, 0, 0], bitangent: [0, 0, -1])
        set.addChild(wallContact.makeEntity(name: "studio-wall-contact", material: materials.aoStrip)!)
        return set
    }

    func buildCabinet() -> Entity {
        let cabinet = Entity()
        cabinet.name = "studio-cabinet"
        let w = Self.halfWidth, d = Self.depth, top = Self.bodyTop, base = Self.base, bay = Self.bayEdge
        let t: Float = 0.024
        var walnut = MeshBuilder()
        var interior = MeshBuilder()
        var linen = MeshBuilder()
        var dark = MeshBuilder()
        var brass = MeshBuilder()
        var led = MeshBuilder()
        var occlusion = MeshBuilder()
        let vertical = UVMapping(scale: 0.9, grain: .y)
        let horizontal = UVMapping(scale: 0.9, grain: .x)

        // Carcass.
        dark.box(min: [-w + 0.03, 0, -d + 0.03], max: [w - 0.03, base, -0.04], bevel: 0.002, uv: horizontal)
        walnut.box(min: [-w, 0, -d], max: [-w + t, top, 0], bevel: 0.003, uv: vertical)
        walnut.box(min: [w - t, 0, -d], max: [w, top, 0], bevel: 0.003, uv: UVMapping(scale: 0.9, grain: .y, offset: [0.3, 0.1]))
        walnut.box(min: [-w, top - t, -d], max: [w, top, 0], bevel: 0.003, uv: horizontal)
        walnut.box(min: [-w - 0.02, top, -d - 0.02], max: [w + 0.02, top + 0.045, 0.02], bevel: 0.004,
                   uv: UVMapping(scale: 0.9, grain: .x, offset: [0.2, 0.5]))
        walnut.box(min: [-w - 0.035, top + 0.045, -d - 0.035], max: [w + 0.035, top + 0.07, 0.035], bevel: 0.005,
                   uv: UVMapping(scale: 0.9, grain: .x, offset: [0.6, 0.1]))
        interior.box(min: [-w + t, base, -d], max: [w - t, base + t, -0.004], bevel: 0.002, uv: horizontal)
        linen.plane(center: [0, (base + top) / 2, -d + 0.012], size: [2 * w - 2 * t, top - base], normal: .z,
                    uv: UVMapping(scale: 0.32, grain: .y))
        occlusion.quad([[-w + t, base + t, -d + 0.014], [w - t, base + t, -d + 0.014], [w - t, top - t, -d + 0.014], [-w + t, top - t, -d + 0.014]],
                       uv: [[0, 1], [1, 1], [1, 0], [0, 0]], normal: [0, 0, 1], tangent: [1, 0, 0], bitangent: [0, -1, 0])

        // Bay dividers.
        for side: Float in [-1, 1] {
            let x = side * bay
            interior.box(min: [x - 0.012, base + t, -d + 0.012], max: [x + 0.012, top - t, -0.008], bevel: 0.002, uv: vertical)
        }
        // Centre bay: hat shelf and shoe shelf.
        for y: Float in [1.80, 0.50] {
            interior.box(min: [-bay + 0.012, y - 0.012, -d + 0.012], max: [bay - 0.012, y + 0.012, -0.008], bevel: 0.002,
                         uv: UVMapping(scale: 0.9, grain: .x, offset: [0, y]))
            led.box(min: [-bay + 0.04, y - 0.016, -0.05], max: [bay - 0.04, y - 0.012, -0.036], bevel: 0)
        }
        led.box(min: [-bay + 0.04, top - t - 0.004, -0.05], max: [bay - 0.04, top - t, -0.036], bevel: 0)
        // Side bays: three shelves each.
        for side: Float in [-1, 1] {
            let x0 = side < 0 ? -w + t : bay + 0.012
            let x1 = side < 0 ? -bay - 0.012 : w - t
            for y: Float in [0.52, 1.095, 1.66] {
                interior.box(min: [x0, y - 0.012, -d + 0.012], max: [x1, y + 0.012, -0.008], bevel: 0.002,
                             uv: UVMapping(scale: 0.9, grain: .x, offset: [side, y]))
            }
            led.box(min: [x0 + 0.02, top - t - 0.004, -0.05], max: [x1 - 0.02, top - t, -0.036], bevel: 0)
        }
        // Brass hanging rail and a lower trouser rail.
        for y: Float in [1.74, 1.08] {
            brass.cylinder(from: [-bay + 0.012, y, -0.27], to: [bay - 0.012, y, -0.27], radius: 0.0105, segments: 20)
        }

        let parts: [(MeshBuilder, any Material, String)] = [
            (walnut, materials.walnut, "studio-carcass"), (interior, materials.walnutInterior, "studio-interior"),
            (linen, materials.linen, "studio-linen"), (dark, materials.walnutDark, "studio-plinth"),
            (brass, materials.brass, "studio-rails"), (led, materials.led, "studio-led"),
            (occlusion, materials.aoCavity, "studio-occlusion")
        ]
        for (builder, material, name) in parts {
            if let entity = builder.makeEntity(name: name, material: material) { cabinet.addChild(entity) }
        }

        // Two shaker doors swung wide open on their hinges.
        for side: Float in [-1, 1] {
            cabinet.addChild(makeOpenDoor(side: side))
        }
        return cabinet
    }

    private func makeOpenDoor(side: Float) -> Entity {
        let w = Self.halfWidth, top = Self.bodyTop, base = Self.base
        let doorW = w - 0.004, doorH = top - base - 0.03, T: Float = 0.022
        // Left leaf extends toward +x from its hinge, right leaf toward -x (built mirrored, no negative scale).
        let dir: Float = side < 0 ? 1 : -1
        func span(_ a: Float, _ b: Float) -> (Float, Float) { (min(a * dir, b * dir), max(a * dir, b * dir)) }
        var builder = MeshBuilder()
        let stile: Float = 0.07, rail: Float = 0.08
        func piece(_ x0: Float, _ x1: Float, _ y0: Float, _ y1: Float, z0: Float = -T, grain: MeshAxis, offset: SIMD2<Float>, bevel: Float = 0.0022) {
            let (a, b) = span(x0, x1)
            builder.box(min: [a, y0, z0], max: [b, y1, 0], bevel: bevel, uv: UVMapping(scale: 0.9, grain: grain, offset: offset))
        }
        piece(0, stile, 0, doorH, grain: .y, offset: [0, 0])
        piece(doorW - stile, doorW, 0, doorH, grain: .y, offset: [0.3, 0])
        piece(stile, doorW - stile, 0, rail, grain: .x, offset: [0, 0.1])
        piece(stile, doorW - stile, doorH - rail, doorH, grain: .x, offset: [0.4, 0.2])
        piece(stile, doorW - stile, doorH * 0.5 - 0.035, doorH * 0.5 + 0.035, grain: .x, offset: [0.7, 0.4])
        piece(stile - 0.002, doorW - stile + 0.002, rail - 0.002, doorH - rail + 0.002, z0: -T, grain: .y, offset: [0.5, 0.3], bevel: 0.004)
        let door = builder.makeEntity(name: "studio-door", material: materials.walnut) ?? ModelEntity()
        var knob = MeshBuilder()
        CabinetBuilder.addKnob(&knob, at: [(doorW - 0.05) * dir, doorH * 0.5, 0])
        if let knobEntity = knob.makeEntity(name: "studio-knob", material: materials.brass) { door.addChild(knobEntity) }

        let pivot = Entity()
        pivot.position = [side * w, base + 0.015, 0.002]
        // Swung outward past 90°: left leaf rotates negative, right leaf positive.
        pivot.orientation = simd_quatf(angle: side < 0 ? -2.05 : 2.05, axis: [0, 1, 0])
        pivot.addChild(door)
        return pivot
    }

    func buildLights(into parent: Entity) {
        let key = SpotLight()
        key.light = SpotLightComponent(color: ScenePalette.warmLight, intensity: 14000, innerAngleInDegrees: 28,
                                       outerAngleInDegrees: 62, attenuationRadius: 9)
        key.shadow = SpotLightComponent.Shadow()
        key.look(at: [0, 1.05, -0.3], from: [0.35, 3.6, 2.6], relativeTo: nil)
        parent.addChild(key)

        let fill = PointLight()
        fill.light = PointLightComponent(color: ScenePalette.warmLight, intensity: 6500, attenuationRadius: 7)
        fill.position = [-1.2, 1.6, 2.2]
        parent.addChild(fill)

        // Gallery-style wash grazing the plaster backdrop above the armoire.
        let wash = SpotLight()
        wash.light = SpotLightComponent(color: UIColor(red: 1.0, green: 0.92, blue: 0.8, alpha: 1), intensity: 16000,
                                        innerAngleInDegrees: 40, outerAngleInDegrees: 95, attenuationRadius: 10)
        wash.look(at: [0, 3.3, -0.64], from: [0, 2.4, 2.6], relativeTo: nil)
        parent.addChild(wash)

        let inside = PointLight()
        inside.light = PointLightComponent(color: ScenePalette.ledLight, intensity: 1400, attenuationRadius: 1.6)
        inside.position = [0, 1.55, -0.12]
        parent.addChild(inside)

        let bounce = PointLight()
        bounce.light = PointLightComponent(color: UIColor(red: 1, green: 0.93, blue: 0.84, alpha: 1), intensity: 3800, attenuationRadius: 6)
        bounce.position = [0, 0.4, 1.4]
        parent.addChild(bounce)
    }
}
