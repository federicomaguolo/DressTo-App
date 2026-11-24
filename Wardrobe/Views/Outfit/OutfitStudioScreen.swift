import SwiftData
import SwiftUI

/// The outfit creator: its own 3D cabinet environment on a single screen. Tap a glass plate to
/// open the lateral picker; pieces appear in the cabinet; Save stores the look with its date.
struct OutfitStudioScreen: View {
    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \ClothingItem.createdAt, order: .reverse) private var items: [ClothingItem]
    @State private var pickerSlot: OutfitSlot?
    @State private var savingPieces: [OutfitSlot: UIImage]?
    @State private var toast: String?
    @State private var orbitAxis: Axis?

    var body: some View {
        let studio = app.studio
        ZStack {
            OutfitRealityView(controller: studio)
                .simultaneousGesture(orbitGesture)

            VStack(spacing: 0) {
                header
                Spacer()
                if app.draft.isEmpty {
                    Text("Tap a glass panel to dress the cabinet")
                        .font(Typography.label)
                        .foregroundStyle(Palette.walnut.opacity(0.8))
                        .padding(.horizontal, 16)
                        .frame(height: 36)
                        .glassEffect(.regular, in: .capsule)
                        .padding(.bottom, 28)
                        .transition(.opacity.combined(with: .move(edge: .bottom)))
                }
            }
            .opacity(pickerSlot == nil ? 1 : 0.0)
            .allowsHitTesting(pickerSlot == nil)

            if let slot = pickerSlot {
                Color.black.opacity(0.12)
                    .ignoresSafeArea()
                    .onTapGesture { closePicker() }
                    .transition(.opacity)
                HStack {
                    Spacer(minLength: 0)
                    SlotPickerPanel(slot: slot,
                                    items: items.filter { slot.categories.contains($0.category) },
                                    selectedID: app.draft[slot],
                                    onSelect: { select($0, for: slot) },
                                    onRemove: { remove(slot) },
                                    onAddNew: { category in
                                        closePicker()
                                        app.startCapture(compartmentID: WardrobeLayout.primary(for: category).id)
                                    },
                                    onClose: closePicker)
                        .containerRelativeFrame(.horizontal) { width, _ in width * 0.84 }
                        .padding(.vertical, 8)
                        .padding(.trailing, 8)
                }
                .transition(.move(edge: .trailing))
            }

            if let toast {
                VStack {
                    Spacer()
                    Label(toast, systemImage: "checkmark.circle")
                        .font(Typography.label)
                        .foregroundStyle(Palette.walnut)
                        .padding(.horizontal, 18)
                        .frame(height: 44)
                        .glassEffect(.regular, in: .capsule)
                        .padding(.bottom, 30)
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(Motion.panel, value: pickerSlot)
        .animation(Motion.quick, value: app.draft.isEmpty)
        .animation(Motion.panel, value: toast)
        .onAppear {
            studio.onSlotTapped = { slot in
                studio.prefetch(items.filter { slot.categories.contains($0.category) }.prefix(12).map(\.visual))
                pickerSlot = slot
                studio.highlightedSlot = slot
            }
            syncScene()
        }
        .onChange(of: app.draft) { _, _ in syncScene() }
        .onChange(of: items.map(\.id)) { _, ids in
            // Drop pieces that were removed from the wardrobe.
            let existing = Set(ids)
            let cleaned = app.draft.filter { existing.contains($0.value) }
            if cleaned != app.draft { app.draft = cleaned }
        }
        .sheet(isPresented: Binding(get: { savingPieces != nil }, set: { if !$0 { savingPieces = nil } })) {
            SaveOutfitSheet(pieces: savingPieces ?? [:]) { name in save(named: name) }
                .presentationDetents([.large])
        }
    }

    // MARK: Header

    private var header: some View {
        VStack(spacing: 10) {
            ZStack {
                VStack(spacing: 4) {
                    Text("Outfit Studio")
                        .font(Typography.screenTitle)
                        .tracking(1.0)
                        .foregroundStyle(Palette.walnut)
                    Text(app.draft.isEmpty ? "Compose a look" : "\(app.draft.count) of 6 pieces")
                        .eyebrowStyle()
                        .contentTransition(.numericText())
                }
                HStack {
                    if !app.draft.isEmpty {
                        GlassIconButton("arrow.counterclockwise", size: 40, label: "Clear outfit") {
                            Haptics.select()
                            app.draft.removeAll()
                        }
                        .transition(.scale.combined(with: .opacity))
                    }
                    Spacer()
                    if !app.draft.isEmpty {
                        GlassCapsuleButton(title: "Save", systemImage: "bookmark", prominent: true) {
                            prepareSave()
                        }
                        .transition(.scale.combined(with: .opacity))
                    }
                }
                .padding(.horizontal, 16)
            }
            Button {
                app.showWardrobe()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "chevron.compact.up")
                        .font(.system(size: 16))
                    Text("Wardrobe")
                        .font(Typography.caption)
                        .tracking(1.4)
                        .textCase(.uppercase)
                }
                .foregroundStyle(Palette.walnut.opacity(0.75))
                .padding(.horizontal, 12)
                .frame(height: 30)
                .glassEffect(.regular.interactive(), in: .capsule)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Or swipe down to go back to the wardrobe")
        }
        .padding(.top, 6)
    }

    // MARK: Actions

    private func select(_ item: ClothingItem, for slot: OutfitSlot) {
        Haptics.select()
        app.draft[slot] = item.id
        closePicker()
    }

    private func remove(_ slot: OutfitSlot) {
        app.draft[slot] = nil
        closePicker()
    }

    private func closePicker() {
        pickerSlot = nil
        app.studio.highlightedSlot = nil
    }

    private func syncScene() {
        var visuals: [OutfitSlot: ItemVisual] = [:]
        for (slot, id) in app.draft {
            if let item = items.first(where: { $0.id == id }) { visuals[slot] = item.visual }
        }
        Task { await app.studio.setSelection(visuals) }
    }

    private func resolvedSelection() -> [OutfitSlot: ClothingItem] {
        var result: [OutfitSlot: ClothingItem] = [:]
        for (slot, id) in app.draft {
            if let item = items.first(where: { $0.id == id }) { result[slot] = item }
        }
        return result
    }

    private func prepareSave() {
        savingPieces = OutfitPreviewRenderer.images(for: resolvedSelection())
    }

    private func save(named name: String) {
        let selection = resolvedSelection()
        let preview = OutfitPreviewRenderer.render(OutfitPreviewRenderer.images(for: selection))
        let outfit = Outfit(name: name, selection: selection.mapValues(\.id), previewData: preview)
        modelContext.insert(outfit)
        try? modelContext.save()
        Haptics.success()
        toast = "Saved to Saved Outfit"
        Task {
            try? await Task.sleep(for: .seconds(2.2))
            toast = nil
        }
    }

    // MARK: Gestures

    private var orbitGesture: some Gesture {
        DragGesture(minimumDistance: 14, coordinateSpace: .global)
            .onChanged { value in
                if orbitAxis == nil {
                    orbitAxis = abs(value.translation.width) > abs(value.translation.height) ? .horizontal : .vertical
                }
                if orbitAxis == .horizontal {
                    app.studio.updateOrbit(translation: value.translation.width)
                } else {
                    app.pageDragChanged(value.translation.height)
                }
            }
            .onEnded { value in
                if orbitAxis == .horizontal {
                    app.studio.endOrbit()
                } else {
                    app.pageDragEnded(translation: value.translation.height, predicted: value.predictedEndTranslation.height)
                }
                orbitAxis = nil
            }
    }
}
