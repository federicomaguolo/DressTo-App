import Foundation
import Observation
import SwiftData
import UIKit

/// State machine for photographing and adding one piece.
@MainActor
@Observable
final class CaptureViewModel {
    enum Stage: Equatable { case camera, processing, review, failed }

    private(set) var stage: Stage = .camera
    /// Square photo shown immediately after capture, while analysis runs.
    private(set) var squarePreview: UIImage?
    /// Final display image (cut-out or rounded photo).
    private(set) var displayImage: UIImage?
    private(set) var result: ProcessedClothing?
    private(set) var isSaving = false

    var category: ClothingCategory {
        didSet {
            guard !isCompartmentFixed, oldValue != category else { return }
            // Keep a compartment the user chose if it still suits the category.
            if WardrobeLayout.compartment(compartmentID)?.category != category {
                compartmentID = WardrobeLayout.primary(for: category).id
            }
        }
    }
    /// Exact cabinet or drawer the piece will be stored in.
    private(set) var compartmentID: String
    /// True when launched from inside a compartment: the category is fixed (the user can still
    /// pick another compartment of the same category).
    let isCompartmentFixed: Bool
    /// Optional name and description typed by the user (searchable).
    var name = ""
    var notes = ""
    /// The user's colour correction; nil means "use what was detected".
    private(set) var chosenColor: ColorFamily?

    /// Final colour of the piece: the user's choice takes priority over detection.
    var colorFamily: ColorFamily? { chosenColor ?? result?.color.family }
    var isColorManual: Bool { chosenColor != nil }
    var colorHex: String {
        if let chosenColor { return chosenColor.swatchHex }
        return result?.color.hex ?? "#9D8F81"
    }

    func chooseColor(_ family: ColorFamily) {
        chosenColor = family == result?.color.family ? nil : family
    }
    private var userPickedCategory = false

    init(request: CaptureRequest) {
        if let id = request.compartmentID, let spec = WardrobeLayout.compartment(id) {
            category = spec.category
            compartmentID = spec.id
            isCompartmentFixed = true
        } else {
            category = .tops
            compartmentID = WardrobeLayout.primary(for: .tops).id
            isCompartmentFixed = false
        }
    }

    var compartment: CompartmentSpec? { WardrobeLayout.compartment(compartmentID) }

    func selectCategory(_ category: ClothingCategory) {
        userPickedCategory = true
        self.category = category
    }

    /// Compartments that make sense for the current category.
    var availableCompartments: [CompartmentSpec] { WardrobeLayout.compartments(in: category) }

    func selectCompartment(_ id: String) {
        guard let spec = WardrobeLayout.compartment(id), spec.category == category else { return }
        compartmentID = id
    }

    func handlePhoto(_ data: Data) async {
        stage = .processing
        displayImage = nil
        result = nil
        squarePreview = await Task.detached(priority: .userInitiated) { () -> UIImage? in
            guard let image = ImageProcessing.cgImage(from: data, maxSide: 1400) else { return nil }
            let side = min(image.width, image.height)
            let rect = CGRect(x: (image.width - side) / 2, y: (image.height - side) / 2, width: side, height: side)
            return image.cropping(to: rect).map { UIImage(cgImage: $0) }
        }.value

        guard let processed = await ClothingProcessor.process(data) else {
            stage = .failed
            return
        }
        result = processed
        if let cg = ImageProcessing.cgImage(from: processed.displayData) {
            displayImage = UIImage(cgImage: cg)
        }
        if !isCompartmentFixed, !userPickedCategory, let suggested = processed.suggestedCategory {
            category = suggested
        }
        stage = .review
    }

    func retake() {
        chosenColor = nil
        stage = .camera
        squarePreview = nil
        displayImage = nil
        result = nil
    }

    /// Persists the analysed piece in its compartment and category.
    @discardableResult
    func save(in context: ModelContext) -> ClothingItem? {
        guard let result, !isSaving else { return nil }
        isSaving = true
        let item = ClothingItem(category: category,
                                compartmentID: compartmentID,
                                colorFamily: result.color.family,
                                colorHex: result.color.hex,
                                secondaryColorFamily: result.color.secondaryFamily,
                                label: result.label,
                                name: Self.cleaned(name),
                                notes: Self.cleaned(notes),
                                hasCutout: result.hasCutout,
                                photoData: result.photoData,
                                displayData: result.displayData,
                                thumbnailData: result.thumbnailData)
        if let chosenColor { item.setColor(chosenColor) }
        context.insert(item)
        try? context.save()
        return item
    }

    private static func cleaned(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
