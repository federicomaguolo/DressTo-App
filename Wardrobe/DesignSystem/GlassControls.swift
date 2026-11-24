import SwiftUI

/// Circular Liquid Glass icon button used for secondary controls (close, flash, retake…).
struct GlassIconButton: View {
    let systemName: String
    var size: CGFloat = 44
    var accessibilityLabel: String
    let action: () -> Void

    init(_ systemName: String, size: CGFloat = 44, label: String, action: @escaping () -> Void) {
        self.systemName = systemName
        self.size = size
        self.accessibilityLabel = label
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: size * 0.36, weight: .medium))
                .foregroundStyle(Palette.walnut)
                .frame(width: size, height: size)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .circle)
        .accessibilityLabel(accessibilityLabel)
    }
}

/// The floating "+" that opens the camera. Walnut-tinted glass, bottom-center in every section.
struct AddPieceButton: View {
    var size: CGFloat = 64
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "plus")
                .font(.system(size: size * 0.36, weight: .light))
                .foregroundStyle(Palette.ivory)
                .frame(width: size, height: size)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.tint(Palette.walnut.opacity(0.78)).interactive(), in: .circle)
        .shadow(color: Palette.walnut.opacity(0.25), radius: 14, y: 6)
        .accessibilityLabel("Add a piece")
        .accessibilityHint("Opens the camera to photograph a clothing item")
    }
}

/// Text capsule on Liquid Glass ("Saved Items", "Save", …).
struct GlassCapsuleButton: View {
    let title: String
    var systemImage: String?
    var prominent = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .font(.system(size: 13, weight: .medium))
                }
                Text(title)
                    .font(Typography.label)
                    .tracking(0.3)
            }
            .foregroundStyle(prominent ? Palette.ivory : Palette.walnut)
            .padding(.horizontal, 13)
            .frame(height: 38)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .glassEffect(prominent ? .regular.tint(Palette.walnut.opacity(0.8)).interactive() : .regular.interactive(),
                     in: .capsule)
    }
}

/// Soft card surface used inside panels (beige, hairline border).
struct CardBackground: View {
    var cornerRadius: CGFloat = 16
    var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(Palette.ivory.opacity(0.75))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(Palette.hairline, lineWidth: 0.5)
            )
    }
}
