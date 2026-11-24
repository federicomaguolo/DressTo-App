import SwiftData
import SwiftUI

/// The popup-like focused view of an open compartment: what's inside, colour filters and the
/// floating "+" that photographs a new piece straight into this compartment.
struct CompartmentPanel: View {
    let spec: CompartmentSpec
    let items: [ClothingItem]
    var onClose: () -> Void
    var onAdd: () -> Void
    var onSelect: (ClothingItem) -> Void

    @State private var filter: ColorFamily?
    @GestureState private var dragOffset: CGFloat = 0

    private var filtered: [ClothingItem] { items.filter { $0.matches(filter) } }

    var body: some View {
        let palette = items.colorFamilies
        VStack(spacing: 0) {
            Capsule()
                .fill(Palette.walnut.opacity(0.2))
                .frame(width: 36, height: 5)
                .padding(.top, 8)

            HStack(alignment: .center, spacing: 12) {
                CategoryIcon(glyph: spec.category.glyph, size: 20, weight: .light)
                    .foregroundStyle(Palette.warmBrown)
                    .frame(width: 30)
                VStack(alignment: .leading, spacing: 2) {
                    Text(spec.title)
                        .font(Typography.panelTitle)
                        .foregroundStyle(Palette.walnut)
                    Text("\(spec.category.title) · \(items.count) \(items.count == 1 ? "piece" : "pieces") · \(spec.locationName)")
                        .font(Typography.caption)
                        .foregroundStyle(Palette.textSecondary)
                }
                Spacer()
                GlassIconButton("xmark", size: 38, label: "Close compartment") { onClose() }
            }
            .padding(.horizontal, 18)
            .padding(.top, 10)

            if !palette.families.isEmpty {
                ColorFilterBar(families: palette.families, selection: $filter, counts: palette.counts)
                    .padding(.horizontal, 18)
                    .padding(.top, 12)
            }

            content
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .glassEffect(.regular.tint(Palette.ivory.opacity(0.55)), in: UnevenRoundedRectangle(topLeadingRadius: 34, topTrailingRadius: 34, style: .continuous))
        .overlay(alignment: .bottom) {
            AddPieceButton(action: onAdd)
                .padding(.bottom, 20)
        }
        .offset(y: max(0, dragOffset))
        .gesture(
            DragGesture(minimumDistance: 8)
                .updating($dragOffset) { value, state, _ in state = value.translation.height }
                .onEnded { value in
                    if value.translation.height > 90 || value.predictedEndTranslation.height > 220 { onClose() }
                }
        )
        .onChange(of: items.count) { _, _ in
            if let filter, !items.contains(where: { $0.matches(filter) }) { self.filter = nil }
        }
    }

    @ViewBuilder
    private var content: some View {
        if items.isEmpty {
            VStack(spacing: 10) {
                Spacer(minLength: 0)
                Text("Nothing here yet")
                    .font(.system(size: 17, weight: .regular))
                    .foregroundStyle(Palette.walnut)
                Text("Tap + to photograph a piece for the \(spec.title.lowercased()).")
                    .font(Typography.body)
                    .foregroundStyle(Palette.textSecondary)
                    .multilineTextAlignment(.center)
                Spacer(minLength: 90)
            }
            .padding(.horizontal, 32)
            .frame(maxWidth: .infinity)
        } else {
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 10) {
                    ForEach(filtered) { item in
                        Button { onSelect(item) } label: {
                            ItemThumbnail(item: item)
                        }
                        .buttonStyle(.plain)
                        .transition(.scale(scale: 0.85).combined(with: .opacity))
                    }
                }
                .padding(.horizontal, 18)
                .padding(.top, 14)
                .padding(.bottom, 110)
                .animation(Motion.content, value: filtered.map(\.id))
            }
            .scrollIndicators(.hidden)
        }
    }
}
