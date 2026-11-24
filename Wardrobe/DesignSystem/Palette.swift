import SwiftUI
import UIKit

/// Warm, natural palette inspired by a luxury walk-in wardrobe:
/// beige & greige bases, taupe & mushroom mid-tones, warm brown & dark walnut contrasts.
nonisolated enum Palette {
    // MARK: Base
    static let ivory = Color(red: 0.976, green: 0.965, blue: 0.945)
    static let beige = Color(red: 0.925, green: 0.894, blue: 0.851)
    static let greige = Color(red: 0.843, green: 0.812, blue: 0.772)

    // MARK: Intermediate
    static let mushroom = Color(red: 0.749, green: 0.706, blue: 0.659)
    static let taupe = Color(red: 0.616, green: 0.561, blue: 0.506)

    // MARK: Contrast
    static let warmBrown = Color(red: 0.455, green: 0.345, blue: 0.263)
    static let walnut = Color(red: 0.231, green: 0.161, blue: 0.118)
    static let brass = Color(red: 0.776, green: 0.627, blue: 0.392)

    // MARK: Semantic
    static let textPrimary = walnut
    static let textSecondary = Color(red: 0.455, green: 0.396, blue: 0.345)
    static let hairline = walnut.opacity(0.12)
    static let surface = ivory.opacity(0.92)
    static let canvas = beige

    /// Warm gradient used behind 3D scenes while they load.
    static let backdrop = LinearGradient(colors: [beige, greige], startPoint: .top, endPoint: .bottom)
}

/// UIKit/RealityKit counterparts (linear-ish sRGB values tuned for PBR rendering).
nonisolated enum ScenePalette {
    static let wallTint = UIColor(red: 0.87, green: 0.83, blue: 0.77, alpha: 1)
    static let ceilingTint = UIColor(red: 1.0, green: 0.985, blue: 0.96, alpha: 1)
    static let linenTint = UIColor(red: 0.80, green: 0.74, blue: 0.67, alpha: 1)
    static let velvetTint = UIColor(red: 0.47, green: 0.42, blue: 0.39, alpha: 1)
    static let upholsteryTint = UIColor(red: 0.98, green: 0.96, blue: 0.93, alpha: 1)
    static let brass = UIColor(red: 0.86, green: 0.70, blue: 0.43, alpha: 1)
    static let darkWalnutTint = UIColor(red: 0.55, green: 0.50, blue: 0.47, alpha: 1)
    static let warmLight = UIColor(red: 1.0, green: 0.87, blue: 0.70, alpha: 1)
    static let ledLight = UIColor(red: 1.0, green: 0.84, blue: 0.62, alpha: 1)
    static let ceilingGlow = UIColor(red: 1.0, green: 0.93, blue: 0.66, alpha: 1)
}
