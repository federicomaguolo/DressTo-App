import SwiftUI
import UIKit

/// Flat-lay composition of an outfit (hat, top, pants, shoes, accessories) on a beige card.
/// Used live in the save sheet and rendered to an image for the Saved Items gallery.
struct OutfitCollage: View {
    let pieces: [OutfitSlot: UIImage]
    var showsPlaceholders = false

    var body: some View {
        GeometryReader { proxy in
            let w = proxy.size.width, h = proxy.size.height
            ZStack {
                LinearGradient(colors: [Palette.ivory, Palette.beige], startPoint: .top, endPoint: .bottom)
                // Soft floor shadow line, like pieces laid on a linen sheet.
                RoundedRectangle(cornerRadius: w * 0.04)
                    .strokeBorder(Palette.walnut.opacity(0.06), lineWidth: 1)
                    .padding(w * 0.03)
                piece(.hat, x: 0.5, y: 0.13, size: 0.26, w: w, h: h)
                piece(.top, x: 0.47, y: 0.37, size: 0.46, w: w, h: h)
                piece(.pants, x: 0.47, y: 0.66, size: 0.42, w: w, h: h)
                piece(.shoes, x: 0.47, y: 0.89, size: 0.26, w: w, h: h)
                piece(.accessory1, x: 0.84, y: 0.36, size: 0.22, w: w, h: h)
                piece(.accessory2, x: 0.84, y: 0.62, size: 0.22, w: w, h: h)
            }
        }
        .aspectRatio(3 / 4, contentMode: .fit)
    }

    @ViewBuilder
    private func piece(_ slot: OutfitSlot, x: CGFloat, y: CGFloat, size: CGFloat, w: CGFloat, h: CGFloat) -> some View {
        let side = w * size
        if let image = pieces[slot] {
            Image(uiImage: image)
                .resizable()
                .scaledToFit()
                .frame(width: side, height: side)
                .shadow(color: Palette.walnut.opacity(0.18), radius: side * 0.05, y: side * 0.03)
                .position(x: w * x, y: h * y)
        } else if showsPlaceholders {
            CategoryIcon(glyph: slot.glyph, size: side * 0.32, weight: .ultraLight)
                .foregroundStyle(Palette.taupe.opacity(0.45))
                .frame(width: side, height: side)
                .position(x: w * x, y: h * y)
        }
    }
}

enum OutfitPreviewRenderer {
    /// Renders the collage to PNG data for persistence.
    @MainActor
    static func render(_ pieces: [OutfitSlot: UIImage]) -> Data? {
        let renderer = ImageRenderer(content: OutfitCollage(pieces: pieces).frame(width: 600, height: 800))
        renderer.scale = 1.5
        renderer.isOpaque = true
        guard let image = renderer.cgImage else { return nil }
        return ImageProcessing.jpegData(image, quality: 0.88)
    }

    /// Display images for the given selection.
    @MainActor
    static func images(for selection: [OutfitSlot: ClothingItem]) -> [OutfitSlot: UIImage] {
        var result: [OutfitSlot: UIImage] = [:]
        for (slot, item) in selection {
            if let cg = ImageProcessing.cgImage(from: item.displayData, maxSide: 700) {
                result[slot] = UIImage(cgImage: cg)
            }
        }
        return result
    }
}
