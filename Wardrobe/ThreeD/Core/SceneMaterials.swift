import RealityKit
import UIKit

/// Physically based materials shared by the wardrobe and the outfit studio.
@MainActor
struct SceneMaterials {
    var walnut: PhysicallyBasedMaterial
    var walnutInterior: PhysicallyBasedMaterial
    var walnutDark: PhysicallyBasedMaterial
    var linen: PhysicallyBasedMaterial
    var velvet: PhysicallyBasedMaterial
    var wall: PhysicallyBasedMaterial
    var ceiling: PhysicallyBasedMaterial
    var floor: PhysicallyBasedMaterial
    var upholstery: PhysicallyBasedMaterial
    var brass: PhysicallyBasedMaterial
    var frostedGlass: PhysicallyBasedMaterial
    var lightDisc: PhysicallyBasedMaterial
    var led: PhysicallyBasedMaterial
    var aoCavity: UnlitMaterial
    var aoStrip: UnlitMaterial
    var softShadow: UnlitMaterial
    var halo: UnlitMaterial
    var lightPool: UnlitMaterial

    private static var cached: SceneMaterials?

    static func load() async -> SceneMaterials {
        if let cached { return cached }
        let lib = TextureLibrary.shared

        // Dark walnut veneer with a satin lacquer.
        var walnut = PhysicallyBasedMaterial()
        if let albedo = await lib.tiled("walnut_albedo", semantic: .color) {
            walnut.baseColor = .init(tint: .white, texture: albedo)
        }
        if let normal = await lib.tiled("walnut_normal", semantic: .normal) {
            walnut.normal = .init(texture: normal)
        }
        if let rough = await lib.tiled("walnut_roughness", semantic: .raw) {
            walnut.roughness = .init(scale: 1.0, texture: rough)
        }
        walnut.metallic = 0.0
        walnut.clearcoat = 0.32
        walnut.clearcoatRoughness = 0.28

        var walnutInterior = walnut
        walnutInterior.clearcoat = 0.1

        var walnutDark = walnut
        walnutDark.baseColor.tint = ScenePalette.darkWalnutTint
        walnutDark.clearcoat = 0.0

        // Mushroom linen for cabinet backs.
        var linen = PhysicallyBasedMaterial()
        if let albedo = await lib.tiled("linen_albedo", semantic: .color) {
            linen.baseColor = .init(tint: ScenePalette.linenTint, texture: albedo)
        }
        if let normal = await lib.tiled("linen_normal", semantic: .normal) {
            linen.normal = .init(texture: normal)
        }
        linen.roughness = 0.95
        linen.metallic = 0.0

        // Taupe velvet for trays.
        var velvet = PhysicallyBasedMaterial()
        if let albedo = await lib.tiled("velvet_albedo", semantic: .color) {
            velvet.baseColor = .init(tint: ScenePalette.velvetTint, texture: albedo)
        }
        velvet.roughness = 0.9
        velvet.sheen = PhysicallyBasedMaterial.SheenColor(tint: UIColor(red: 0.85, green: 0.78, blue: 0.72, alpha: 1))

        // Greige lime-plaster walls and warm white ceiling.
        var wall = PhysicallyBasedMaterial()
        if let albedo = await lib.tiled("plaster_albedo", semantic: .color) {
            wall.baseColor = .init(tint: ScenePalette.wallTint, texture: albedo)
        }
        if let normal = await lib.tiled("plaster_normal", semantic: .normal) {
            wall.normal = .init(texture: normal)
        }
        wall.roughness = 0.92
        var ceiling = wall
        ceiling.baseColor.tint = ScenePalette.ceilingTint

        // Pale white-washed oak floor.
        var floor = PhysicallyBasedMaterial()
        if let albedo = await lib.tiled("oak_floor_albedo", semantic: .color) {
            floor.baseColor = .init(tint: .white, texture: albedo)
        }
        if let normal = await lib.tiled("oak_floor_normal", semantic: .normal) {
            floor.normal = .init(texture: normal)
        }
        if let rough = await lib.tiled("oak_floor_roughness", semantic: .raw) {
            floor.roughness = .init(scale: 1.0, texture: rough)
        }
        floor.clearcoat = 0.12
        floor.clearcoatRoughness = 0.4

        // Ivory bouclé with diamond tufting (the ottoman).
        var upholstery = PhysicallyBasedMaterial()
        if let albedo = await lib.tiled("upholstery_albedo", semantic: .color) {
            upholstery.baseColor = .init(tint: ScenePalette.upholsteryTint, texture: albedo)
        }
        if let normal = await lib.tiled("upholstery_normal", semantic: .normal) {
            upholstery.normal = .init(texture: normal)
        }
        upholstery.roughness = 0.88
        upholstery.sheen = PhysicallyBasedMaterial.SheenColor(tint: UIColor(white: 0.9, alpha: 1))

        // Satin brass hardware.
        var brass = PhysicallyBasedMaterial()
        brass.baseColor = .init(tint: ScenePalette.brass)
        brass.metallic = 1.0
        brass.roughness = 0.3
        if let normal = await lib.tiled("brushed_normal", semantic: .normal) {
            brass.normal = .init(texture: normal)
        }

        var frostedGlass = PhysicallyBasedMaterial()
        frostedGlass.baseColor = .init(tint: UIColor(red: 0.98, green: 0.97, blue: 0.95, alpha: 1))
        frostedGlass.roughness = 0.18
        frostedGlass.metallic = 0.0
        frostedGlass.clearcoat = 1.0
        frostedGlass.blending = .transparent(opacity: 0.28)
        frostedGlass.faceCulling = .none

        // Emissive diffusers go through tone mapping like everything else, so they stay luminous
        // without leaving the displayable range when SwiftUI composites the view.
        func emissive(_ color: UIColor, intensity: Float) -> PhysicallyBasedMaterial {
            var material = PhysicallyBasedMaterial()
            material.baseColor = .init(tint: color)
            material.emissiveColor = .init(color: color)
            material.emissiveIntensity = intensity
            material.roughness = 1.0
            material.metallic = 0.0
            return material
        }
        let lightDisc = emissive(ScenePalette.ceilingGlow, intensity: 2.2)
        let led = emissive(ScenePalette.ledLight, intensity: 3.0)

        func decal(_ name: String, tint: UIColor) async -> UnlitMaterial {
            var material = UnlitMaterial()
            if let texture = await lib.clamped(name, semantic: .color) {
                material.color = .init(tint: tint, texture: texture)
            }
            material.blending = .transparent(opacity: 1.0)
            return material
        }

        let result = SceneMaterials(
            walnut: walnut,
            walnutInterior: walnutInterior,
            walnutDark: walnutDark,
            linen: linen,
            velvet: velvet,
            wall: wall,
            ceiling: ceiling,
            floor: floor,
            upholstery: upholstery,
            brass: brass,
            frostedGlass: frostedGlass,
            lightDisc: lightDisc,
            led: led,
            aoCavity: await decal("ao_cavity", tint: .black),
            aoStrip: await decal("ao_strip", tint: .black),
            softShadow: await decal("shadow_soft", tint: .black),
            halo: await decal("light_halo", tint: .white),
            lightPool: await decal("light_pool", tint: .white)
        )
        cached = result
        return result
    }

    /// Warm interior environment used for image-based lighting and reflections.
    static func environment() async -> EnvironmentResource? {
        guard let image = TextureLibrary.shared.cgImage(named: "environment_closet") else {
            Diagnostics.log("environment: image missing")
            return nil
        }
        Diagnostics.log("environment: creating")
        // Keeps a skybox texture alongside the prefiltered lighting, which ImageBasedLightComponent requires.
        return try? await EnvironmentResource(equirectangular: image, withName: "closet-environment")
    }
}
