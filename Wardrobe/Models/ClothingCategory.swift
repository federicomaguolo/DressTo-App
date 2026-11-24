import Foundation

/// Wardrobe categories. Every compartment of the 3D wardrobe belongs to exactly one.
nonisolated enum ClothingCategory: String, CaseIterable, Codable, Identifiable, Sendable {
    case hats
    case tops
    case outerwear
    case pants
    case shoes
    case accessories

    var id: String { rawValue }

    var title: String {
        switch self {
        case .hats: "Hats"
        case .tops: "Tops"
        case .outerwear: "Outerwear"
        case .pants: "Pants"
        case .shoes: "Shoes"
        case .accessories: "Accessories"
        }
    }

    var singularTitle: String {
        switch self {
        case .hats: "Hat"
        case .tops: "Top"
        case .outerwear: "Outerwear"
        case .pants: "Pants"
        case .shoes: "Shoes"
        case .accessories: "Accessory"
        }
    }

    var glyph: CategoryIcon.Glyph {
        switch self {
        case .hats: .symbol("hat.widebrim")
        case .tops: .symbol("tshirt")
        case .outerwear: .symbol("coat")
        case .pants: .trousers
        case .shoes: .symbol("shoe")
        case .accessories: .symbol("handbag")
        }
    }

    /// Keywords matched against Vision image-classification identifiers to suggest a category.
    var classifierKeywords: [String] {
        switch self {
        case .hats: ["hat", "cap", "beanie", "headwear", "helmet", "beret", "fedora", "sombrero"]
        case .tops: ["shirt", "t_shirt", "tshirt", "blouse", "sweater", "sweatshirt", "hoodie", "top", "polo",
                     "jersey", "cardigan", "tank", "knit", "dress", "camisole", "tunic"]
        case .outerwear: ["coat", "jacket", "parka", "blazer", "raincoat", "trench", "overcoat", "vest", "suit",
                          "windbreaker", "poncho", "cape"]
        case .pants: ["jeans", "pants", "trousers", "denim", "shorts", "leggings", "skirt", "chinos", "slacks"]
        case .shoes: ["shoe", "footwear", "sneaker", "boot", "sandal", "heel", "loafer", "slipper", "clog",
                      "moccasin", "pump", "trainer", "espadrille"]
        case .accessories: ["bag", "handbag", "purse", "backpack", "wallet", "belt", "watch", "sunglasses",
                            "eyeglasses", "glasses", "jewelry", "necklace", "bracelet", "ring", "earring", "scarf",
                            "tie", "glove", "umbrella", "clutch", "tote", "satchel"]
        }
    }
}
