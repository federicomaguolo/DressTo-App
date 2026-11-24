import UIKit
import Foundation
import ImageIO
import RealityKit

/// Lightweight, Sendable snapshot of a clothing item for the 3D scenes.
nonisolated struct ItemVisual: Sendable, Identifiable, Equatable {
    let id: UUID
    let category: ClothingCategory
    let displayData: Data
    let hasCutout: Bool

    static func == (lhs: ItemVisual, rhs: ItemVisual) -> Bool { lhs.id == rhs.id }
}

extension ClothingItem {
    var visual: ItemVisual {
        ItemVisual(id: id, category: category, displayData: displayData, hasCutout: hasCutout)
    }
}

/// Decodes clothing images into RealityKit textures once and keeps them for reuse.
@MainActor
final class ItemTextureCache {
    static let shared = ItemTextureCache()

    private var textures: [UUID: TextureResource] = [:]
    private var pending: [UUID: Task<TextureResource?, Never>] = [:]

    func texture(for visual: ItemVisual) async -> TextureResource? {
        if let cached = textures[visual.id] { return cached }
        if let task = pending[visual.id] { return await task.value }
        let data = visual.displayData
        let id = visual.id
        let task = Task<TextureResource?, Never> { @MainActor in
            let image = await Task.detached(priority: .userInitiated) { () -> CGImage? in
                guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
                let options: [CFString: Any] = [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceThumbnailMaxPixelSize: 512,
                    kCGImageSourceCreateThumbnailWithTransform: true
                ]
                return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
            }.value
            guard let image else { return nil }
            return try? await TextureResource(image: image, withName: "item-\(id.uuidString)",
                                              options: .init(semantic: .color))
        }
        pending[id] = task
        let result = await task.value
        pending[id] = nil
        if let result { textures[id] = result }
        return result
    }

    func evict(_ id: UUID) {
        textures[id] = nil
    }

    /// Material for a clothing card: matte, double sided, alpha-tested so cut-outs keep their silhouette.
    func material(for visual: ItemVisual) async -> PhysicallyBasedMaterial? {
        guard let texture = await texture(for: visual) else { return nil }
        var material = PhysicallyBasedMaterial()
        material.baseColor = .init(tint: .white, texture: MaterialParameters.Texture(texture, sampler: TextureLibrary.clampedSampler))
        material.roughness = 0.82
        material.metallic = 0.0
        material.opacityThreshold = 0.45
        material.faceCulling = .none
        return material
    }
}
