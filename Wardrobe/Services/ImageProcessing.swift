import CoreGraphics
import Foundation
import ImageIO
#if canImport(UIKit)
import UIKit
#endif
import UniformTypeIdentifiers

/// Pure image utilities used by the capture pipeline. Safe to call off the main actor.
nonisolated enum ImageProcessing {
    static let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!

    #if canImport(UIKit)
    /// Upright, centre-cropped square of `side` pixels (matches the 1:1 viewfinder).
    static func squareImage(from image: UIImage, side: Int = 1200) -> CGImage? {
        let size = image.size
        guard size.width > 0, size.height > 0 else { return nil }
        let crop = min(size.width, size.height)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format)
        let scale = CGFloat(side) / crop
        let rendered = renderer.image { _ in
            // UIImage.draw honours imageOrientation, so the result is upright.
            let drawSize = CGSize(width: size.width * scale, height: size.height * scale)
            let origin = CGPoint(x: (CGFloat(side) - drawSize.width) / 2, y: (CGFloat(side) - drawSize.height) / 2)
            image.draw(in: CGRect(origin: origin, size: drawSize))
        }
        return rendered.cgImage
    }
    #endif

    /// Draws `image` into a new RGBA context of the given size (premultiplied alpha).
    static func redraw(_ image: CGImage, width: Int, height: Int, opaqueBackground: CGColor? = nil) -> CGImage? {
        guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: sRGB, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.interpolationQuality = .high
        if let opaqueBackground {
            ctx.setFillColor(opaqueBackground)
            ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return ctx.makeImage()
    }

    static func resized(_ image: CGImage, maxSide: Int) -> CGImage? {
        let scale = min(1, CGFloat(maxSide) / CGFloat(max(image.width, image.height)))
        let w = max(1, Int(CGFloat(image.width) * scale)), h = max(1, Int(CGFloat(image.height) * scale))
        return redraw(image, width: w, height: h)
    }

    /// Photo with soft rounded corners and transparent outside — used when no cut-out is available.
    static func roundedCard(from image: CGImage, side: Int = 900, cornerFraction: CGFloat = 0.08) -> CGImage? {
        guard let ctx = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: sRGB, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let rect = CGRect(x: 0, y: 0, width: side, height: side)
        let radius = CGFloat(side) * cornerFraction
        ctx.addPath(CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil))
        ctx.clip()
        ctx.interpolationQuality = .high
        ctx.draw(image, in: rect)
        return ctx.makeImage()
    }

    /// Crops a cut-out to the bounding box of its visible pixels and centres it on a transparent square.
    static func trimmedSquare(fromCutout image: CGImage, side: Int = 1024, padding: CGFloat = 0.06) -> CGImage? {
        guard let rgba = redraw(image, width: image.width, height: image.height),
              let data = rgba.dataProvider?.data, let bytes = CFDataGetBytePtr(data) else { return nil }
        let w = rgba.width, h = rgba.height, stride = rgba.bytesPerRow
        var minX = w, minY = h, maxX = -1, maxY = -1
        for y in 0..<h {
            let row = bytes + y * stride
            for x in 0..<w where row[x * 4 + 3] > 24 {
                minX = min(minX, x); maxX = max(maxX, x)
                minY = min(minY, y); maxY = max(maxY, y)
            }
        }
        guard maxX > minX, maxY > minY else { return nil }
        let boxW = CGFloat(maxX - minX + 1), boxH = CGFloat(maxY - minY + 1)
        guard let cropped = rgba.cropping(to: CGRect(x: minX, y: minY, width: Int(boxW), height: Int(boxH))),
              let ctx = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: sRGB, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let usable = CGFloat(side) * (1 - padding * 2)
        let scale = usable / max(boxW, boxH)
        let drawW = boxW * scale, drawH = boxH * scale
        ctx.interpolationQuality = .high
        ctx.draw(cropped, in: CGRect(x: (CGFloat(side) - drawW) / 2, y: (CGFloat(side) - drawH) / 2, width: drawW, height: drawH))
        return ctx.makeImage()
    }

    /// Fraction of pixels with meaningful alpha — used to reject empty or degenerate masks.
    static func coverage(of image: CGImage) -> Double {
        guard let small = redraw(image, width: 64, height: 64),
              let data = small.dataProvider?.data, let bytes = CFDataGetBytePtr(data) else { return 0 }
        var count = 0
        for y in 0..<64 {
            let row = bytes + y * small.bytesPerRow
            for x in 0..<64 where row[x * 4 + 3] > 128 { count += 1 }
        }
        return Double(count) / 4096
    }

    static func pngData(_ image: CGImage) -> Data? {
        encode(image, type: .png, quality: nil)
    }

    static func jpegData(_ image: CGImage, quality: CGFloat = 0.86) -> Data? {
        encode(image, type: .jpeg, quality: quality)
    }

    private static func encode(_ image: CGImage, type: UTType, quality: CGFloat?) -> Data? {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil) else { return nil }
        var options: [CFString: Any] = [:]
        if let quality { options[kCGImageDestinationLossyCompressionQuality] = quality }
        CGImageDestinationAddImage(dest, image, options as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return data as Data
    }

    static func cgImage(from data: Data, maxSide: Int? = nil) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        if let maxSide {
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceThumbnailMaxPixelSize: maxSide,
                kCGImageSourceCreateThumbnailWithTransform: true
            ]
            return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
        }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }
}
