import SwiftData
import SwiftUI
import UIKit

/// Detail of one piece: large image, detected colour, location, and actions (move, delete).
struct ItemDetailView: View {
    @Bindable var item: ClothingItem
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @State private var confirmDelete = false
    @State private var image: UIImage?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 22) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 28, style: .continuous)
                            .fill(LinearGradient(colors: [Palette.ivory, Palette.beige], startPoint: .top, endPoint: .bottom))
                        if let image {
                            Image(uiImage: image)
                                .resizable()
                                .scaledToFit()
                                .padding(item.hasCutout ? 28 : 0)
                                .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                        }
                    }
                    .aspectRatio(1, contentMode: .fit)
                    .padding(10)
                    .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 38, style: .continuous))

                    ItemNameFields(name: optionalText(\.name), notes: optionalText(\.notes),
                                   namePlaceholder: item.label ?? "\(item.colorFamily.title) \(item.category.singularTitle.lowercased())")
                        .padding(.horizontal, 16)
                        .padding(.vertical, 6)
                        .background(CardBackground(cornerRadius: 18))

                    VStack(spacing: 0) {
                        detailRow("Colour") {
                            ColorChoiceButton(family: item.colorFamily, hex: item.colorHex,
                                              secondary: item.secondaryColorFamily,
                                              detected: item.detectedColorFamily,
                                              isManual: item.isColorManual) { family in
                                item.setColor(family)
                                try? modelContext.save()
                            }
                        }
                        Divider().overlay(Palette.hairline)
                        detailRow("Category") { Text(item.category.title) }
                        Divider().overlay(Palette.hairline)
                        detailRow("Kept in") {
                            Text(WardrobeLayout.compartment(item.compartmentID)?.title ?? "—")
                        }
                        Divider().overlay(Palette.hairline)
                        detailRow("Added") { Text(item.createdAt.formatted(date: .abbreviated, time: .omitted)) }
                    }
                    .padding(.horizontal, 16)
                    .background(CardBackground(cornerRadius: 18))

                    Menu {
                        ForEach(WardrobeLayout.compartments(in: item.category)) { spec in
                            Button {
                                item.compartmentID = spec.id
                                try? modelContext.save()
                                Haptics.success()
                            } label: {
                                if spec.id == item.compartmentID {
                                    Label(spec.title, systemImage: "checkmark")
                                } else {
                                    Text("\(spec.title) — \(spec.locationName)")
                                }
                            }
                        }
                    } label: {
                        Label("Move to another compartment", systemImage: "arrow.left.arrow.right")
                            .font(.system(size: 16, weight: .medium))
                            .frame(maxWidth: .infinity)
                            .frame(height: 48)
                    }
                    .buttonStyle(.glass)
                    .tint(Palette.walnut)

                    Button(role: .destructive) {
                        confirmDelete = true
                    } label: {
                        Label("Remove from Wardrobe", systemImage: "trash")
                            .font(.system(size: 16, weight: .medium))
                            .frame(maxWidth: .infinity)
                            .frame(height: 48)
                    }
                    .buttonStyle(.glass)
                }
                .padding(20)
            }
            .background(Palette.beige.opacity(0.6).ignoresSafeArea())
            .navigationTitle(item.displayName)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .confirmationDialog("Remove this piece?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Remove", role: .destructive) { delete() }
            } message: {
                Text("It will be removed from its compartment. Saved outfits keep their preview image.")
            }
            .onDisappear { try? modelContext.save() }
            .task {
                let data = item.displayData
                image = await Task.detached { ImageProcessing.cgImage(from: data, maxSide: 1100).map { UIImage(cgImage: $0) } }.value
            }
        }
    }

    /// Edits an optional text property, storing nil when left empty.
    private func optionalText(_ keyPath: ReferenceWritableKeyPath<ClothingItem, String?>) -> Binding<String> {
        Binding(get: { item[keyPath: keyPath] ?? "" },
                set: { item[keyPath: keyPath] = $0.isEmpty ? nil : $0 })
    }

    private func detailRow<V: View>(_ title: String, @ViewBuilder value: () -> V) -> some View {
        HStack {
            Text(title).eyebrowStyle()
            Spacer()
            value()
                .font(Typography.body)
                .foregroundStyle(Palette.walnut)
        }
        .frame(height: 48)
    }

    private func delete() {
        let id = item.id
        modelContext.delete(item)
        try? modelContext.save()
        ThumbnailCache.shared.remove(id)
        ItemTextureCache.shared.evict(id)
        Haptics.warning()
        dismiss()
    }
}

/// Name and description fields for a piece (used when adding and in the detail view); both are
/// optional and searchable.
struct ItemNameFields: View {
    @Binding var name: String
    @Binding var notes: String
    var namePlaceholder: String

    var body: some View {
        VStack(spacing: 0) {
            TextField("Name", text: $name, prompt: Text(namePlaceholder).foregroundStyle(Palette.taupe))
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(Palette.walnut)
                .submitLabel(.next)
                .textInputAutocapitalization(.sentences)
                .frame(minHeight: 44)
                .accessibilityLabel("Name")
            Divider().overlay(Palette.hairline)
            TextField("Description", text: $notes,
                      prompt: Text("Description — fabric, brand, occasion").foregroundStyle(Palette.taupe),
                      axis: .vertical)
                .font(Typography.body)
                .foregroundStyle(Palette.walnut)
                .lineLimit(1...3)
                .frame(minHeight: 44)
                .accessibilityLabel("Description")
        }
    }
}
