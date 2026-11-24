import SwiftData
import SwiftUI
import UIKit

/// Gallery of saved outfits with their names, dates and previews.
struct SavedItemsView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Outfit.createdAt, order: .reverse) private var outfits: [Outfit]
    @State private var renaming: Outfit?
    @State private var newName = ""

    var body: some View {
        ScrollView {
            if outfits.isEmpty {
                emptyState
            } else {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14)], spacing: 22) {
                    ForEach(outfits) { outfit in
                        NavigationLink(value: AppRoute.outfit(outfit.id)) {
                            OutfitCard(outfit: outfit)
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button("Open in Outfit Studio", systemImage: "hanger") { open(outfit) }
                            Button("Rename", systemImage: "pencil") {
                                newName = outfit.name
                                renaming = outfit
                            }
                            Button("Delete", systemImage: "trash", role: .destructive) {
                                modelContext.delete(outfit)
                                try? modelContext.save()
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
        }
        .background(LinearGradient(colors: [Palette.ivory, Palette.beige], startPoint: .top, endPoint: .bottom).ignoresSafeArea())
        .navigationTitle("Saved Outfit")
        .navigationBarTitleDisplayMode(.large)
        .alert("Rename outfit", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Name", text: $newName)
            Button("Save") {
                if let renaming, !newName.trimmingCharacters(in: .whitespaces).isEmpty {
                    renaming.name = newName
                    try? modelContext.save()
                }
                renaming = nil
            }
            Button("Cancel", role: .cancel) { renaming = nil }
        }
    }

    private func open(_ outfit: Outfit) {
        app.draft = outfit.selection
        app.path = NavigationPath()
        app.showStudio()
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            Image(systemName: "hanger")
                .font(.system(size: 44, weight: .ultraLight))
                .foregroundStyle(Palette.taupe)
            Text("No saved outfits yet")
                .font(.system(size: 20))
                .foregroundStyle(Palette.walnut)
            Text("Compose a look in the Outfit Studio and tap Save — it will appear here with its date.")
                .font(Typography.body)
                .foregroundStyle(Palette.textSecondary)
                .multilineTextAlignment(.center)
            Button {
                app.path = NavigationPath()
                app.showStudio()
            } label: {
                Text("Open Outfit Studio")
                    .font(.system(size: 15, weight: .medium))
                    .padding(.horizontal, 8)
                    .frame(height: 44)
            }
            .buttonStyle(.glassProminent)
            .tint(Palette.walnut)
            .padding(.top, 6)
        }
        .padding(40)
        .padding(.top, 80)
    }
}

/// One saved outfit in the gallery.
struct OutfitCard: View {
    let outfit: Outfit
    @State private var preview: UIImage?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Palette.ivory)
                if let preview {
                    Image(uiImage: preview).resizable().scaledToFill()
                }
            }
            .aspectRatio(3 / 4, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Palette.hairline, lineWidth: 0.5))
            .shadow(color: Palette.walnut.opacity(0.1), radius: 10, y: 6)

            VStack(alignment: .leading, spacing: 2) {
                Text(outfit.name)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Palette.walnut)
                    .lineLimit(1)
                Text(outfit.createdAt.formatted(date: .abbreviated, time: .omitted))
                    .font(Typography.caption)
                    .foregroundStyle(Palette.textSecondary)
            }
            .padding(.horizontal, 4)
        }
        .task(id: outfit.id) {
            guard let data = outfit.previewData else { return }
            preview = await Task.detached { ImageProcessing.cgImage(from: data, maxSide: 700).map { UIImage(cgImage: $0) } }.value
        }
        .accessibilityElement(children: .combine)
    }
}
