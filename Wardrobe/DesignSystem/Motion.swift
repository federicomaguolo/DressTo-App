import SwiftUI

/// Shared animation timings so every transition in the app moves with the same character:
/// critically damped or lightly damped springs, no bounces, no linear fades.
enum Motion {
    /// Travelling between the wardrobe and the outfit studio.
    static let page = Animation.spring(response: 0.6, dampingFraction: 0.9)
    /// Panels and popups appearing over a 3D scene (focus panel, slot picker).
    static let panel = Animation.spring(response: 0.48, dampingFraction: 0.9)
    /// Small state changes: labels, indicators, chips, toasts.
    static let quick = Animation.spring(response: 0.32, dampingFraction: 0.92)
    /// Content within a panel re-laying out (filters, lists).
    static let content = Animation.spring(response: 0.38, dampingFraction: 0.9)
}
