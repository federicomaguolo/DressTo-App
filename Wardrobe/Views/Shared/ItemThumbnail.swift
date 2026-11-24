import SwiftUI
import UIKit

/// Decodes and caches small thumbnails so grids scroll smoothly.
@MainActor
final class ThumbnailCache {
    static let shared = ThumbnailCache()
    private let cache = NSCache<NSUUID, UIImage>()

    func image(for item: ClothingItem) -> UIImage? {
        if let cached = cache.object(forKey: item.id as NSUUID) { return cached }
        guard let image = UIImage(data: item.thumbnailData) else { return nil }
        cache.setObject(image, forKey: item.id as NSUUID)
        return image
    }

    func remove(_ id: UUID) { cache.removeObject(forKey: id as NSUUID) }
}

/// A clothing piece presented like a boutique catalogue tile: cut-out on a soft beige card.
struct ItemThumbnail: View {
    let item: ClothingItem
    var cornerRadius: CGFloat = 14
    var showsColor = true

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(LinearGradient(colors: [Palette.beige, Palette.greige.opacity(0.9)], startPoint: .top, endPoint: .bottom))
            if let image = ThumbnailCache.shared.image(for: item) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .padding(item.hasCutout ? 10 : 0)
                    .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            }
            if showsColor {
                Circle()
                    .fill(Color(hex: item.colorHex))
                    .frame(width: 10, height: 10)
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.9), lineWidth: 1.5))
                    .padding(7)
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(Palette.hairline, lineWidth: 0.5)
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(item.displayName)
    }
}
