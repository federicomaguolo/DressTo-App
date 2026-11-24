import SwiftUI

/// SF Pro based type scale with restrained weights and generous tracking.
nonisolated enum Typography {
    static let screenTitle = Font.system(size: 24, weight: .light)
    /// The main wardrobe screen's title: SF Pro bold, a touch larger than other screen titles.
    static let wardrobeTitle = Font.system(size: 27, weight: .bold)
    static let sectionTitle = Font.system(size: 20, weight: .regular)
    static let panelTitle = Font.system(size: 19, weight: .medium)
    static let body = Font.system(size: 15, weight: .regular)
    static let label = Font.system(size: 13, weight: .medium)
    static let caption = Font.system(size: 11, weight: .medium)
    static let eyebrow = Font.system(size: 10, weight: .semibold)
    /// Caption under the wardrobe title (wall name), slightly larger than other eyebrows.
    static let wardrobeSubtitle = Font.system(size: 11.5, weight: .semibold)
}

extension View {
    /// Small uppercase label used for section and location captions.
    func eyebrowStyle(_ font: Font = Typography.eyebrow) -> some View {
        self.font(font)
            .tracking(1.6)
            .textCase(.uppercase)
            .foregroundStyle(Palette.textSecondary)
    }
}
