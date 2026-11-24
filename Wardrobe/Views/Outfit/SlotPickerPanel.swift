import SwiftData
import SwiftUI

/// Lateral panel listing the pieces that can fill one outfit slot, with colour filters.
struct SlotPickerPanel: View {
    let slot: OutfitSlot
    let items: [ClothingItem]
    let selectedID: UUID?
    var onSelect: (ClothingItem) -> Void
    var onRemove: () -> Void
    var onAddNew: (ClothingCategory) -> Void
    var onClose: () -> Void

    @State private var filter: ColorFamily?
    @State private var category: ClothingCategory?

    private var scoped: [ClothingItem] {
        items.filter { item in category.map { item.category == $0 } ?? true }
    }

    private var visible: [ClothingItem] { scoped.filter { $0.matches(filter) } }

    var body: some View {
        let palette = scoped.colorFamilies
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                CategoryIcon(glyph: slot.glyph, size: 22, weight: .light)
                    .foregroundStyle(Palette.warmBrown)
                    .frame(width: 30)
                VStack(alignment: .leading, spacing: 2) {
                    Text(slot.pickerTitle)
                        .font(Typography.panelTitle)
                        .foregroundStyle(Palette.walnut)
                    Text("\(items.count) \(items.count == 1 ? "piece" : "pieces") in your wardrobe")
                        .font(Typography.caption)
                        .foregroundStyle(Palette.textSecondary)
                }
                Spacer(minLength: 8)
                GlassIconButton("xmark", size: 38, label: "Close") { onClose() }
            }
            .padding(.horizontal, 18)
            .padding(.top, 18)

            if slot.categories.count > 1 {
                Picker("Category", selection: $category) {
                    Text("All").tag(ClothingCategory?.none)
                    ForEach(slot.categories) { Text($0.title).tag(Optional($0)) }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 18)
                .padding(.top, 14)
            }

            if !palette.families.isEmpty {
                ColorFilterBar(families: palette.families, selection: $filter, counts: palette.counts)
                    .padding(.horizontal, 18)
                    .padding(.top, 12)
            }

            if items.isEmpty {
                emptyState
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                        ForEach(visible) { item in
                            Button { onSelect(item) } label: {
                                ItemThumbnail(item: item, cornerRadius: 16)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                                            .strokeBorder(Palette.walnut, lineWidth: item.id == selectedID ? 2 : 0)
                                    )
                                    .overlay(alignment: .topTrailing) {
                                        if item.id == selectedID {
                                            Image(systemName: "checkmark.circle.fill")
                                                .font(.system(size: 18))
                                                .foregroundStyle(Palette.ivory, Palette.walnut)
                                                .padding(6)
                                        }
                                    }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 14)
                    .animation(Motion.content, value: visible.map(\.id))
                }
                .scrollIndicators(.hidden)
            }

            if selectedID != nil {
                Button(role: .destructive) { onRemove() } label: {
                    Label("Remove from outfit", systemImage: "minus.circle")
                        .font(.system(size: 15, weight: .medium))
                        .frame(maxWidth: .infinity)
                        .frame(height: 46)
                }
                .buttonStyle(.glass)
                .padding(.horizontal, 18)
                .padding(.bottom, 18)
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .glassEffect(.regular.tint(Palette.ivory.opacity(0.6)), in: RoundedRectangle(cornerRadius: 32, style: .continuous))
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            Spacer()
            CategoryIcon(glyph: slot.glyph, size: 40, weight: .ultraLight)
                .foregroundStyle(Palette.taupe)
            Text("No \(slot.categories.map(\.title).joined(separator: " or ").lowercased()) yet")
                .font(.system(size: 17))
                .foregroundStyle(Palette.walnut)
            Button {
                onAddNew(slot.categories[0])
            } label: {
                Label("Photograph one", systemImage: "camera")
                    .font(.system(size: 15, weight: .medium))
                    .padding(.horizontal, 6)
                    .frame(height: 42)
            }
            .buttonStyle(.glassProminent)
            .tint(Palette.walnut)
            Spacer()
        }
        .frame(maxWidth: .infinity)
        .padding(24)
    }
}
