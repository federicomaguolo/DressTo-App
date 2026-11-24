import Foundation

/// The six positions of the Outfit Studio cabinet.
nonisolated enum OutfitSlot: String, CaseIterable, Codable, Identifiable, Sendable {
    case hat, top, pants, shoes, accessory1, accessory2

    var id: String { rawValue }

    var title: String {
        switch self {
        case .hat: "Hat"
        case .top: "Top"
        case .pants: "Pants"
        case .shoes: "Shoes"
        case .accessory1: "Accessory 1"
        case .accessory2: "Accessory 2"
        }
    }

    var pickerTitle: String {
        switch self {
        case .hat: "Choose a hat"
        case .top: "Choose a top"
        case .pants: "Choose pants"
        case .shoes: "Choose shoes"
        case .accessory1, .accessory2: "Choose an accessory"
        }
    }

    var glyph: CategoryIcon.Glyph {
        switch self {
        case .hat: .symbol("hat.widebrim")
        case .top: .symbol("tshirt")
        case .pants: .trousers
        case .shoes: .symbol("shoe")
        case .accessory1: .symbol("handbag")
        case .accessory2: .symbol("sunglasses")
        }
    }

    /// Wardrobe categories whose pieces can fill this slot.
    var categories: [ClothingCategory] {
        switch self {
        case .hat: [.hats]
        case .top: [.tops, .outerwear]
        case .pants: [.pants]
        case .shoes: [.shoes]
        case .accessory1, .accessory2: [.accessories]
        }
    }
}
