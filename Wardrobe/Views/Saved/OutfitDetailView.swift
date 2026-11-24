import SwiftData
import SwiftUI
import UIKit

/// A saved outfit: its composition, the pieces it references, and actions.
struct OutfitDetailView: View {
    let outfit: Outfit
    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Query private var items: [ClothingItem]
    @State private var confirmDelete = false
    @State private var renaming = false
    @State private var newName = ""

    private var pieces: [(OutfitSlot, ClothingItem?)] {
        OutfitSlot.allCases.compactMap { slot in
            guard let id = outfit.itemID(for: slot) else { return nil }
            return (slot, items.first { $0.id == id })
        }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                OutfitCollage(pieces: livePieces, showsPlaceholders: true)
                    .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
                    .padding(8)
                    .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 34, style: .continuous))
                    .padding(.horizontal, 30)

                VStack(spacing: 4) {
                    Text(outfit.createdAt.formatted(date: .complete, time: .omitted))
                        .font(Typography.label)
                        .foregroundStyle(Palette.textSecondary)
                    Text("\(outfit.pieceCount) \(outfit.pieceCount == 1 ? "piece" : "pieces")")
                        .eyebrowStyle()
                }

                VStack(spacing: 0) {
                    ForEach(Array(pieces.enumerated()), id: \.offset) { index, entry in
                        if index > 0 { Divider().overlay(Palette.hairline) }
                        HStack(spacing: 14) {
                            if let item = entry.1 {
                                ItemThumbnail(item: item, cornerRadius: 10, showsColor: false).frame(width: 52)
                            } else {
                                RoundedRectangle(cornerRadius: 10).fill(Palette.greige.opacity(0.4)).frame(width: 52, height: 52)
                                    .overlay(CategoryIcon(glyph: entry.0.glyph, size: 18).foregroundStyle(Palette.taupe))
                            }
                            VStack(alignment: .leading, spacing: 2) {
                                Text(entry.0.title).eyebrowStyle()
                                Text(entry.1?.displayName ?? "No longer in your wardrobe")
                                    .font(Typography.body)
                                    .foregroundStyle(entry.1 == nil ? Palette.textSecondary : Palette.walnut)
                            }
                            Spacer()
                            if let item = entry.1 {
                                Circle().fill(Color(hex: item.colorHex)).frame(width: 12, height: 12)
                                    .overlay(Circle().strokeBorder(Palette.walnut.opacity(0.25), lineWidth: 0.5))
                            }
                        }
                        .padding(.vertical, 10)
                    }
                }
                .padding(.horizontal, 16)
                .background(CardBackground(cornerRadius: 18))
                .padding(.horizontal, 16)

                Button {
                    app.draft = outfit.selection.filter { entry in items.contains { $0.id == entry.value } }
                    app.path = NavigationPath()
                    app.showStudio()
                } label: {
                    Label("Open in Outfit Studio", systemImage: "hanger")
                        .font(.system(size: 16, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .frame(height: 50)
                }
                .buttonStyle(.glassProminent)
                .tint(Palette.walnut)
                .padding(.horizontal, 16)
            }
            .padding(.vertical, 16)
        }
        .background(LinearGradient(colors: [Palette.ivory, Palette.beige], startPoint: .top, endPoint: .bottom).ignoresSafeArea())
        .navigationTitle(outfit.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button("Rename", systemImage: "pencil") {
                        newName = outfit.name
                        renaming = true
                    }
                    Button("Delete", systemImage: "trash", role: .destructive) { confirmDelete = true }
                } label: {
                    Image(systemName: "ellipsis")
                }
            }
        }
        .confirmationDialog("Delete this outfit?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                modelContext.delete(outfit)
                try? modelContext.save()
                dismiss()
            }
        }
        .alert("Rename outfit", isPresented: $renaming) {
            TextField("Name", text: $newName)
            Button("Save") {
                let trimmed = newName.trimmingCharacters(in: .whitespaces)
                if !trimmed.isEmpty { outfit.name = trimmed; try? modelContext.save() }
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    /// Current images of the referenced pieces; falls back to the stored preview when pieces were removed.
    private var livePieces: [OutfitSlot: UIImage] {
        var selection: [OutfitSlot: ClothingItem] = [:]
        for (slot, item) in pieces { if let item { selection[slot] = item } }
        return OutfitPreviewRenderer.images(for: selection)
    }
}
