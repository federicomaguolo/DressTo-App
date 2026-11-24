import Foundation
import ImageIO
import Metal
import RealityKit

/// Loads the baked PBR textures shipped in the bundle (Resources/Textures) and caches them.
@MainActor
final class TextureLibrary {
    static let shared = TextureLibrary()

    private var cache: [String: TextureResource] = [:]

    /// Repeat-addressed, anisotropic sampler for tiled surfaces.
    static let tiledSampler: MaterialParameters.Texture.Sampler = {
        let descriptor = MTLSamplerDescriptor()
        descriptor.sAddressMode = .repeat
        descriptor.tAddressMode = .repeat
        descriptor.minFilter = .linear
        descriptor.magFilter = .linear
        descriptor.mipFilter = .linear
        descriptor.maxAnisotropy = 8
        return MaterialParameters.Texture.Sampler(descriptor)
    }()

    static let clampedSampler: MaterialParameters.Texture.Sampler = {
        let descriptor = MTLSamplerDescriptor()
        descriptor.sAddressMode = .clampToEdge
        descriptor.tAddressMode = .clampToEdge
        descriptor.minFilter = .linear
        descriptor.magFilter = .linear
        descriptor.mipFilter = .linear
        return MaterialParameters.Texture.Sampler(descriptor)
    }()

    func texture(_ name: String, semantic: TextureResource.Semantic) async -> TextureResource? {
        let key = "\(name)#\(semantic)"
        if let cached = cache[key] { return cached }
        guard let url = Bundle.main.url(forResource: name, withExtension: "png") else {
            Diagnostics.log("texture \(name): MISSING from bundle")
            return nil
        }
        let image = await Task.detached(priority: .userInitiated) { () -> CGImage? in
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
            return CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
        }.value
        guard let image else {
            Diagnostics.log("texture \(name): decode failed")
            return nil
        }
        Diagnostics.log("texture \(name): creating \(image.width)x\(image.height)")
        do {
            let resource = try await TextureResource(image: image, withName: name, options: .init(semantic: semantic))
            cache[key] = resource
            Diagnostics.log("texture \(name): ok")
            return resource
        } catch {
            Diagnostics.log("texture \(name): FAILED \(error)")
            return nil
        }
    }

    func tiled(_ name: String, semantic: TextureResource.Semantic) async -> MaterialParameters.Texture? {
        guard let resource = await texture(name, semantic: semantic) else { return nil }
        return MaterialParameters.Texture(resource, sampler: Self.tiledSampler)
    }

    func clamped(_ name: String, semantic: TextureResource.Semantic) async -> MaterialParameters.Texture? {
        guard let resource = await texture(name, semantic: semantic) else { return nil }
        return MaterialParameters.Texture(resource, sampler: Self.clampedSampler)
    }

    func cgImage(named name: String) -> CGImage? {
        guard let url = Bundle.main.url(forResource: name, withExtension: "png"),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }
}
