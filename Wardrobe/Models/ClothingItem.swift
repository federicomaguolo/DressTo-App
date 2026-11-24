import Foundation
import SwiftData

/// A photographed piece of clothing stored in one wardrobe compartment.
@Model
final class ClothingItem {
    @Attribute(.unique) var id: UUID
    var createdAt: Date
    /// Raw value of `ClothingCategory`.
    var categoryRaw: String
    /// Identifier of the `CompartmentSpec` (drawer / door) the piece lives in.
    var compartmentID: String
    /// Raw value of the item's final `ColorFamily`: the detected one, or the user's correction.
    /// Every filter and label reads this.
    var colorFamilyRaw: String
    /// Colour dot shown for the item as "#RRGGBB" (the measured colour, or the chosen swatch).
    var colorHex: String
    /// True when the user picked the colour by hand; automatic detection never overrides it.
    var isColorManual: Bool = false
    /// What automatic detection found, kept so a correction can be undone. Nil for items saved
    /// before corrections existed (their `colorFamilyRaw` / `colorHex` are the detected values).
    var detectedColorFamilyRaw: String?
    var detectedColorHex: String?
    /// Optional secondary colour family (patterned / two-tone garments).
    var secondaryColorFamilyRaw: String?
    /// Label suggested by the on-device classifier (e.g. "Jeans"), if any.
    var label: String?
    /// True when the display image is a background-free cut-out of the garment.
    var hasCutout: Bool
    /// Name given by the user (e.g. "Linen summer shirt"). Optional: older pieces have none.
    var name: String?
    /// Free-text description (fabric, brand, occasion…), searchable.
    var notes: String?

    /// Square 1:1 photo as captured (JPEG).
    @Attribute(.externalStorage) var photoData: Data
    /// Display image with alpha: garment cut-out, or the rounded photo when segmentation was unavailable (PNG).
    @Attribute(.externalStorage) var displayData: Data
    /// Small square thumbnail for grids (PNG with alpha).
    @Attribute(.externalStorage) var thumbnailData: Data

    init(id: UUID = UUID(),
         createdAt: Date = .now,
         category: ClothingCategory,
         compartmentID: String,
         colorFamily: ColorFamily,
         colorHex: String,
         secondaryColorFamily: ColorFamily?,
         label: String?,
         name: String? = nil,
         notes: String? = nil,
         hasCutout: Bool,
         photoData: Data,
         displayData: Data,
         thumbnailData: Data) {
        self.id = id
        self.createdAt = createdAt
        self.categoryRaw = category.rawValue
        self.compartmentID = compartmentID
        self.colorFamilyRaw = colorFamily.rawValue
        self.colorHex = colorHex
        self.detectedColorFamilyRaw = colorFamily.rawValue
        self.detectedColorHex = colorHex
        self.secondaryColorFamilyRaw = secondaryColorFamily?.rawValue
        self.label = label
        self.hasCutout = hasCutout
        self.name = name
        self.notes = notes
        self.photoData = photoData
        self.displayData = displayData
        self.thumbnailData = thumbnailData
    }

    var category: ClothingCategory {
        get { ClothingCategory(rawValue: categoryRaw) ?? .tops }
        set { categoryRaw = newValue.rawValue }
    }

    var colorFamily: ColorFamily {
        ColorFamily(rawValue: colorFamilyRaw) ?? .grey
    }

    var secondaryColorFamily: ColorFamily? {
        secondaryColorFamilyRaw.flatMap(ColorFamily.init(rawValue:))
    }

    /// The automatically detected family (falls back to the current one for older items).
    var detectedColorFamily: ColorFamily {
        detectedColorFamilyRaw.flatMap(ColorFamily.init(rawValue:)) ?? colorFamily
    }

    /// Applies the user's colour choice. Choosing the detected colour again returns to automatic.
    func setColor(_ family: ColorFamily) {
        if detectedColorFamilyRaw == nil {
            // First correction of an item: remember what detection had found.
            detectedColorFamilyRaw = colorFamilyRaw
            detectedColorHex = colorHex
        }
        let detected = detectedColorFamily
        colorFamilyRaw = family.rawValue
        if family == detected {
            isColorManual = false
            colorHex = detectedColorHex ?? family.swatchHex
        } else {
            isColorManual = true
            colorHex = family.swatchHex
        }
        if secondaryColorFamilyRaw == family.rawValue { secondaryColorFamilyRaw = nil }
    }

    /// Matches a colour filter on either the dominant or the secondary family.
    func matches(_ family: ColorFamily?) -> Bool {
        guard let family else { return true }
        return colorFamily == family || secondaryColorFamily == family
    }

    var displayName: String {
        if let name, !name.trimmingCharacters(in: .whitespaces).isEmpty { return name }
        if let label, !label.isEmpty { return label }
        return "\(colorFamily.title) \(category.singularTitle.lowercased())"
    }
}
