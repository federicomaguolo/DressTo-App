import SwiftUI

/// Minimal colour selector: "All" plus a swatch for every colour family present.
/// The selected swatch expands to reveal its name.
struct ColorFilterBar: View {
    let families: [ColorFamily]
    @Binding var selection: ColorFamily?
    var counts: [ColorFamily: Int] = [:]

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                allChip
                ForEach(families) { family in
                    swatch(family)
                }
            }
            .padding(.horizontal, 2)
            .padding(.vertical, 3)
        }
        .scrollClipDisabled()
        .sensoryFeedback(.selection, trigger: selection)
        .animation(Motion.quick, value: selection)
    }

    private var allChip: some View {
        let selected = selection == nil
        return Button { selection = nil } label: {
            Text("All")
                .font(Typography.label)
                .foregroundStyle(selected ? Palette.ivory : Palette.walnut)
                .padding(.horizontal, 13)
                .frame(height: 30)
                .background(Capsule().fill(selected ? Palette.walnut : Palette.ivory.opacity(0.55)))
                .overlay(Capsule().strokeBorder(Palette.hairline, lineWidth: selected ? 0 : 0.5))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func swatch(_ family: ColorFamily) -> some View {
        let selected = selection == family
        return Button { selection = selected ? nil : family } label: {
            HStack(spacing: 6) {
                Circle()
                    .fill(family.swatch)
                    .frame(width: 18, height: 18)
                    .overlay(Circle().strokeBorder(Color.black.opacity(0.1), lineWidth: 0.5))
                if selected {
                    Text(family.title)
                        .font(Typography.label)
                        .foregroundStyle(Palette.walnut)
                        .fixedSize()
                        .transition(.opacity.combined(with: .move(edge: .leading)))
                    if let count = counts[family] {
                        Text("\(count)")
                            .font(Typography.caption)
                            .foregroundStyle(Palette.textSecondary)
                    }
                }
            }
            .padding(.horizontal, selected ? 10 : 6)
            .frame(height: 30)
            .background(Capsule().fill(Palette.ivory.opacity(selected ? 0.95 : 0.4)))
            .overlay(Capsule().strokeBorder(selected ? Palette.walnut.opacity(0.55) : Palette.hairline, lineWidth: selected ? 1 : 0.5))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(family.title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

extension Array where Element == ClothingItem {
    /// Colour families present (dominant or secondary), in palette order, with counts.
    var colorFamilies: (families: [ColorFamily], counts: [ColorFamily: Int]) {
        var counts: [ColorFamily: Int] = [:]
        for item in self {
            counts[item.colorFamily, default: 0] += 1
            if let secondary = item.secondaryColorFamily, secondary != item.colorFamily {
                counts[secondary, default: 0] += 1
            }
        }
        return (ColorFamily.allCases.filter { counts[$0] != nil }, counts)
    }
}
