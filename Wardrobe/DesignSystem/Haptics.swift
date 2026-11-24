import UIKit

/// Thin wrapper around UIKit feedback generators for imperative call sites (3D controllers).
@MainActor
enum Haptics {
    private static let soft = UIImpactFeedbackGenerator(style: .soft)
    private static let light = UIImpactFeedbackGenerator(style: .light)
    private static let rigid = UIImpactFeedbackGenerator(style: .rigid)
    private static let selection = UISelectionFeedbackGenerator()
    private static let notification = UINotificationFeedbackGenerator()

    /// A cabinet door unlatching or a drawer starting to slide.
    static func open() { rigid.impactOccurred(intensity: 0.55) }
    /// A door or drawer settling closed.
    static func close() { soft.impactOccurred(intensity: 0.8) }
    /// Snapping to a new viewpoint.
    static func step() { light.impactOccurred(intensity: 0.5) }
    /// A new piece settling into its compartment.
    static func place() { soft.impactOccurred(intensity: 0.6) }
    static func select() { selection.selectionChanged() }
    static func success() { notification.notificationOccurred(.success) }
    static func warning() { notification.notificationOccurred(.warning) }
}
