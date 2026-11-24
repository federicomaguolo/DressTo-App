import SwiftUI

/// Two full-screen 3D environments stacked vertically: the wardrobe above, the outfit studio
/// below. A vertical swipe travels between them with a depth transition (the outgoing scene
/// recedes and dims while the incoming one rises into place).
struct EnvironmentPager: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        GeometryReader { proxy in
            // Pages keep their safe-area insets (their 3D views extend under the bars themselves),
            // so they travel by the full screen height to stay clear of each other.
            let height = proxy.size.height + proxy.safeAreaInsets.top + proxy.safeAreaInsets.bottom
            let base: CGFloat = app.page == .wardrobe ? 0 : -height
            let offset = base + app.pageDragOffset
            // 0 = wardrobe fully shown, 1 = studio fully shown.
            let progress = min(max(-offset / max(height, 1), 0), 1)

            ZStack(alignment: .top) {
                WardrobeScreen()
                    .frame(width: proxy.size.width, height: proxy.size.height)
                    .opacity(progress > 0.995 ? 0 : 1)
                    .scaleEffect(1 - 0.07 * progress, anchor: .top)
                    .overlay(Color.black.opacity(0.32 * progress).ignoresSafeArea().allowsHitTesting(false))
                    .offset(y: offset * 0.55)
                    .allowsHitTesting(app.page == .wardrobe)
                    .accessibilityHidden(app.page != .wardrobe)

                OutfitStudioScreen()
                    .frame(width: proxy.size.width, height: proxy.size.height)
                    .opacity(progress < 0.005 ? 0 : 1)
                    .scaleEffect(0.93 + 0.07 * progress, anchor: .bottom)
                    .overlay(Palette.walnut.opacity(0.35 * (1 - progress)).ignoresSafeArea().allowsHitTesting(false))
                    .offset(y: height + offset)
                    .allowsHitTesting(app.page == .studio)
                    .accessibilityHidden(app.page != .studio)
            }
            .onAppear { app.pageTravel = height }
            .onChange(of: height) { _, value in app.pageTravel = value }
        }
        .background(Palette.walnut.ignoresSafeArea())
    }
}
