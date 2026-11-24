import SwiftUI

/// Swatch grid for confirming or correcting a piece's colour. The detected colour is marked, the
/// current choice carries a check, and picking the detected colour returns to automatic.
struct ColorPalettePicker: View {
    let selection: ColorFamily
    let detected: ColorFamily?
    let onSelect: (ColorFamily) -> Void

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: 4)

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("Colour").eyebrowStyle()
                Spacer()
                if let detected {
                    Label("Detected: \(detected.title)", systemImage: "sparkles")
                        .font(Typography.caption)
                        .foregroundStyle(Palette.textSecondary)
                        .labelStyle(.titleAndIcon)
                }
            }
            LazyVGrid(columns: columns, spacing: 10) {
                ForEach(ColorFamily.allCases) { family in
                    swatch(family)
                }
            }
        }
        .padding(16)
        .frame(width: 320)
        .presentationBackground(Palette.ivory.opacity(0.9))
    }

    private func swatch(_ family: ColorFamily) -> some View {
        let selected = family == selection
        return Button {
            onSelect(family)
        } label: {
            VStack(spacing: 5) {
                ZStack {
                    Circle()
                        .fill(family.swatch)
                        .overlay(Circle().strokeBorder(Color.black.opacity(family.isLight ? 0.14 : 0.06), lineWidth: 0.5))
                        .frame(width: 38, height: 38)
                    if selected {
                        Image(systemName: "checkmark")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(family.isLight ? Palette.walnut : Palette.ivory)
                    }
                }
                .padding(3)
                .overlay(Circle().strokeBorder(selected ? Palette.walnut : .clear, lineWidth: 1.5))
                .overlay(alignment: .topTrailing) {
                    if family == detected && !selected {
                        Image(systemName: "sparkles")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(Palette.walnut)
                            .padding(3)
                            .background(Circle().fill(Palette.ivory))
                            .offset(x: 3, y: -3)
                    }
                }
                Text(family.title)
                    .font(.system(size: 11, weight: selected ? .semibold : .regular))
                    .foregroundStyle(Palette.walnut)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(family.title + (family == detected ? ", detected" : ""))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Tappable colour summary ("● Navy & white  ✎") that opens the palette in a popover.
struct ColorChoiceButton: View {
    let family: ColorFamily
    let hex: String
    let secondary: ColorFamily?
    let detected: ColorFamily?
    let isManual: Bool
    let onSelect: (ColorFamily) -> Void
    @State private var isPresented = false

    var body: some View {
        Button {
            Haptics.select()
            isPresented = true
        } label: {
            HStack(spacing: 10) {
                Circle()
                    .fill(Color(hex: hex))
                    .frame(width: 22, height: 22)
                    .overlay(Circle().strokeBorder(Palette.hairline, lineWidth: 1))
                Text(family.title)
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(Palette.walnut)
                    .contentTransition(.opacity)
                if let secondary, secondary != family {
                    Text("& \(secondary.title.lowercased())")
                        .font(.system(size: 15))
                        .foregroundStyle(Palette.textSecondary)
                }
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Palette.taupe)
                if isManual {
                    Text("Edited")
                        .font(Typography.caption)
                        .foregroundStyle(Palette.textSecondary)
                        .padding(.horizontal, 7)
                        .frame(height: 20)
                        .background(Capsule().fill(Palette.beige))
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Colour: \(family.title)\(isManual ? ", chosen by you" : ", detected")")
        .accessibilityHint("Choose a different colour")
        .popover(isPresented: $isPresented, arrowEdge: .bottom) {
            ColorPalettePicker(selection: family, detected: detected) { choice in
                withAnimation(Motion.quick) { onSelect(choice) }
                Haptics.select()
                isPresented = false
            }
            .presentationCompactAdaptation(.popover)
        }
    }
}
