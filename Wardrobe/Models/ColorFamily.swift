import SwiftUI

/// Named colour families used for filtering and manual correction. Detection maps the garment's
/// colour to the perceptually closest reference swatch (CIEDE2000 in CIELAB space).
///
/// Raw values are stored in SwiftData, so existing cases must never be renamed; new cases are
/// simply additional values.
nonisolated enum ColorFamily: String, CaseIterable, Codable, Identifiable, Sendable {
    // Neutrals
    case black, grey, white, cream, beige, camel, brown
    // Warm
    case burgundy, red, pink, orange, yellow
    // Cool
    case olive, green, teal, lightBlue, blue, navy, purple

    var id: String { rawValue }

    var title: String {
        switch self {
        case .lightBlue: "Light Blue"
        default: rawValue.capitalized
        }
    }

    /// Representative swatch shown in filters, pickers and colour dots.
    var swatchRGB: SIMD3<Float> {
        switch self {
        case .black: [0.11, 0.10, 0.10]
        case .grey: [0.56, 0.55, 0.54]
        case .white: [0.97, 0.97, 0.96]
        case .cream: [0.95, 0.91, 0.81]
        case .beige: [0.84, 0.76, 0.63]
        case .camel: [0.74, 0.56, 0.36]
        case .brown: [0.45, 0.31, 0.20]
        case .burgundy: [0.47, 0.11, 0.17]
        case .red: [0.76, 0.15, 0.15]
        case .pink: [0.91, 0.64, 0.70]
        case .orange: [0.88, 0.50, 0.22]
        case .yellow: [0.93, 0.80, 0.33]
        case .olive: [0.44, 0.44, 0.24]
        case .green: [0.24, 0.47, 0.30]
        case .teal: [0.13, 0.45, 0.46]
        case .lightBlue: [0.64, 0.77, 0.89]
        case .blue: [0.24, 0.42, 0.72]
        case .navy: [0.14, 0.18, 0.31]
        case .purple: [0.47, 0.32, 0.60]
        }
    }

    var swatch: Color {
        Color(red: Double(swatchRGB.x), green: Double(swatchRGB.y), blue: Double(swatchRGB.z))
    }

    /// "#RRGGBB" of the swatch (used as the item's dot colour after a manual correction).
    var swatchHex: String {
        let c = swatchRGB * 255
        return String(format: "#%02X%02X%02X", Int(c.x.rounded()), Int(c.y.rounded()), Int(c.z.rounded()))
    }

    /// Light swatches need a visible outline on light backgrounds.
    var isLight: Bool {
        let c = swatchRGB
        return 0.2126 * c.x + 0.7152 * c.y + 0.0722 * c.z > 0.7
    }

    /// sRGB reference colours (0…1): several per family to cover tints, shades and fabric names.
    var references: [SIMD3<Float>] {
        switch self {
        case .black: [[0.05, 0.05, 0.05], [0.12, 0.12, 0.12], [0.15, 0.15, 0.17], [0.13, 0.12, 0.11]]
        case .grey: [[0.26, 0.26, 0.27], [0.36, 0.36, 0.37], [0.47, 0.47, 0.47], [0.60, 0.60, 0.60],
                     [0.72, 0.72, 0.71], [0.40, 0.41, 0.44], [0.55, 0.56, 0.59], [0.50, 0.49, 0.46]]
        case .white: [[0.98, 0.98, 0.97], [0.93, 0.93, 0.92], [0.88, 0.89, 0.90], [0.84, 0.84, 0.83]]
        case .cream: [[0.96, 0.93, 0.84], [0.94, 0.90, 0.79], [0.92, 0.89, 0.81], [0.97, 0.94, 0.86]]
        case .beige: [[0.87, 0.80, 0.68], [0.83, 0.74, 0.60], [0.78, 0.70, 0.58], [0.72, 0.65, 0.54],
                      [0.80, 0.75, 0.66], [0.66, 0.60, 0.50]]
        case .camel: [[0.76, 0.58, 0.38], [0.72, 0.53, 0.32], [0.68, 0.50, 0.33], [0.80, 0.62, 0.42]]
        case .brown: [[0.40, 0.26, 0.16], [0.52, 0.35, 0.22], [0.30, 0.20, 0.14], [0.58, 0.41, 0.27],
                      [0.24, 0.17, 0.13], [0.45, 0.35, 0.28], [0.36, 0.28, 0.22]]
        case .burgundy: [[0.45, 0.10, 0.16], [0.38, 0.08, 0.13], [0.52, 0.14, 0.20], [0.33, 0.10, 0.12],
                         [0.45, 0.16, 0.22]]
        case .red: [[0.78, 0.12, 0.13], [0.88, 0.20, 0.18], [0.66, 0.10, 0.12], [0.82, 0.30, 0.28],
                    [0.72, 0.18, 0.20]]
        case .pink: [[0.96, 0.75, 0.80], [0.91, 0.58, 0.67], [0.85, 0.40, 0.56], [0.93, 0.80, 0.78],
                     [0.80, 0.50, 0.56], [0.88, 0.67, 0.68]]
        case .orange: [[0.93, 0.50, 0.15], [0.97, 0.62, 0.30], [0.82, 0.40, 0.16], [0.90, 0.55, 0.40],
                       [0.78, 0.36, 0.18]]
        case .yellow: [[0.97, 0.85, 0.25], [0.95, 0.90, 0.55], [0.88, 0.74, 0.20], [0.98, 0.94, 0.68],
                       [0.85, 0.72, 0.30]]
        case .olive: [[0.42, 0.42, 0.20], [0.50, 0.49, 0.28], [0.35, 0.36, 0.20], [0.56, 0.55, 0.36],
                      [0.30, 0.32, 0.18]]
        case .green: [[0.18, 0.48, 0.28], [0.40, 0.62, 0.40], [0.12, 0.32, 0.20], [0.60, 0.75, 0.60],
                      [0.28, 0.55, 0.30], [0.20, 0.40, 0.25]]
        case .teal: [[0.10, 0.45, 0.46], [0.15, 0.55, 0.55], [0.08, 0.34, 0.36], [0.30, 0.60, 0.60]]
        case .lightBlue: [[0.64, 0.77, 0.89], [0.55, 0.70, 0.86], [0.72, 0.82, 0.92], [0.60, 0.72, 0.80]]
        case .blue: [[0.18, 0.36, 0.72], [0.30, 0.50, 0.80], [0.24, 0.36, 0.55], [0.30, 0.45, 0.62],
                     [0.15, 0.50, 0.78], [0.20, 0.30, 0.52]]
        case .navy: [[0.10, 0.13, 0.25], [0.13, 0.17, 0.32], [0.12, 0.15, 0.22], [0.16, 0.20, 0.36]]
        case .purple: [[0.42, 0.24, 0.55], [0.62, 0.50, 0.76], [0.32, 0.18, 0.40], [0.55, 0.30, 0.55]]
        }
    }
}

extension Color {
    /// Builds a colour from a "#RRGGBB" string; falls back to taupe.
    init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        var value: UInt64 = 0
        guard cleaned.count == 6, Scanner(string: cleaned).scanHexInt64(&value) else {
            self = Palette.taupe
            return
        }
        self = Color(red: Double((value >> 16) & 0xFF) / 255,
                     green: Double((value >> 8) & 0xFF) / 255,
                     blue: Double(value & 0xFF) / 255)
    }
}
