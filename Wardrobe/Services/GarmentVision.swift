import CoreImage
import CoreVideo
import Foundation
import Vision

/// On-device Vision (Core ML backed) analysis of a garment photo.
nonisolated enum GarmentVision {
    private static let ciContext = CIContext(options: [.cacheIntermediates: false])

    /// Lifts the garment off its background with Vision's foreground-instance segmentation.
    /// Returns a transparent cut-out at the input resolution, or nil when segmentation isn't
    /// available (e.g. the Simulator) or found nothing plausible.
    static func cutout(of image: CGImage) async -> CGImage? {
        let handler = ImageRequestHandler(image)
        let request = GenerateForegroundInstanceMaskRequest()
        do {
            guard let observation = try await handler.perform(request), !observation.allInstances.isEmpty else { return nil }
            // All foreground instances: a garment is often split into parts (sleeves, straps, a pair of shoes).
            let instances = observation.allInstances
            let buffer = try observation.generateMaskedImage(for: instances, imageFrom: handler,
                                                             croppedToInstancesExtent: false)
            let ciImage = CIImage(cvPixelBuffer: buffer)
            guard let cg = ciContext.createCGImage(ciImage, from: ciImage.extent, format: .RGBA8,
                                                   colorSpace: ImageProcessing.sRGB) else { return nil }
            let coverage = ImageProcessing.coverage(of: cg)
            return (coverage > 0.02 && coverage < 0.97) ? cg : nil
        } catch {
            return nil
        }
    }

    /// Suggests a wardrobe category (and a readable label) using Vision's built-in image classifier.
    static func classify(_ image: CGImage) async -> (category: ClothingCategory, label: String)? {
        let handler = ImageRequestHandler(image)
        let request = ClassifyImageRequest()
        guard let observations = try? await handler.perform(request) else { return nil }
        for observation in observations.prefix(25) where observation.confidence > 0.08 {
            let identifier = observation.identifier.lowercased()
            for category in ClothingCategory.allCases {
                if category.classifierKeywords.contains(where: { identifier.contains($0) }) {
                    return (category, prettify(observation.identifier))
                }
            }
        }
        return nil
    }

    private static func prettify(_ identifier: String) -> String {
        identifier
            .replacingOccurrences(of: "_", with: " ")
            .split(separator: " ")
            .map { $0.prefix(1).uppercased() + $0.dropFirst() }
            .joined(separator: " ")
    }
}

/// Everything derived from one photo, ready to be stored.
nonisolated struct ProcessedClothing: Sendable {
    let photoData: Data
    let displayData: Data
    let thumbnailData: Data
    let hasCutout: Bool
    let color: ColorAnalysis
    let suggestedCategory: ClothingCategory?
    let label: String?
}

nonisolated enum ClothingProcessor {
    /// Full pipeline: 1:1 crop → segmentation → colour analysis → classification → encoded assets.
    /// Runs on a background executor.
    @concurrent
    static func process(_ photo: Data) async -> ProcessedClothing? {
        guard let source = ImageProcessing.cgImage(from: photo, maxSide: 2400) else { return nil }
        let squareSide = min(source.width, source.height)
        let cropRect = CGRect(x: (source.width - squareSide) / 2, y: (source.height - squareSide) / 2,
                              width: squareSide, height: squareSide)
        guard let cropped = source.cropping(to: cropRect),
              let square = ImageProcessing.redraw(cropped, width: min(squareSide, 1200), height: min(squareSide, 1200),
                                                  opaqueBackground: CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)) else {
            return nil
        }

        async let cutoutTask = GarmentVision.cutout(of: square)
        async let classificationTask = GarmentVision.classify(square)
        // Vision subject lifting first; a backdrop-model segmentation when it's unavailable.
        let cutout = await cutoutTask ?? BackgroundRemoval.cutout(from: square)
        let classification = await classificationTask

        let color = ColorAnalyzer.analyze(image: square, cutout: cutout)
        let display: CGImage? = {
            if let cutout, let trimmed = ImageProcessing.trimmedSquare(fromCutout: cutout) { return trimmed }
            return ImageProcessing.roundedCard(from: square)
        }()
        guard let display,
              let photoData = ImageProcessing.jpegData(square),
              let displayData = ImageProcessing.pngData(display),
              let thumb = ImageProcessing.resized(display, maxSide: 360),
              let thumbnailData = ImageProcessing.pngData(thumb) else { return nil }

        return ProcessedClothing(photoData: photoData, displayData: displayData, thumbnailData: thumbnailData,
                                 hasCutout: cutout != nil, color: color,
                                 suggestedCategory: classification?.category, label: classification?.label)
    }
}
