import Foundation
import SwiftData

/// A saved look composed in the Outfit Studio. Slots reference `ClothingItem.id`s so the outfit
/// survives app relaunches; a rendered preview keeps it presentable even if a piece is later removed.
@Model
final class Outfit {
    @Attribute(.unique) var id: UUID
    var name: String
    var createdAt: Date
    var hatID: UUID?
    var topID: UUID?
    var pantsID: UUID?
    var shoesID: UUID?
    var accessory1ID: UUID?
    var accessory2ID: UUID?
    @Attribute(.externalStorage) var previewData: Data?

    init(id: UUID = UUID(), name: String, createdAt: Date = .now, selection: [OutfitSlot: UUID], previewData: Data?) {
        self.id = id
        self.name = name
        self.createdAt = createdAt
        self.previewData = previewData
        apply(selection)
    }

    func itemID(for slot: OutfitSlot) -> UUID? {
        switch slot {
        case .hat: hatID
        case .top: topID
        case .pants: pantsID
        case .shoes: shoesID
        case .accessory1: accessory1ID
        case .accessory2: accessory2ID
        }
    }

    var selection: [OutfitSlot: UUID] {
        var result: [OutfitSlot: UUID] = [:]
        for slot in OutfitSlot.allCases {
            if let id = itemID(for: slot) { result[slot] = id }
        }
        return result
    }

    func apply(_ selection: [OutfitSlot: UUID]) {
        hatID = selection[.hat]
        topID = selection[.top]
        pantsID = selection[.pants]
        shoesID = selection[.shoes]
        accessory1ID = selection[.accessory1]
        accessory2ID = selection[.accessory2]
    }

    var pieceCount: Int { selection.count }
}
