import SwiftData
import SwiftUI

/// Main screen: the interactive 3D walk-in wardrobe.
struct WardrobeScreen: View {
    @Environment(AppModel.self) private var app
    @Query(sort: \ClothingItem.createdAt, order: .reverse) private var items: [ClothingItem]
    @State private var selectedItem: ClothingItem?
    /// Horizontal drags drive the camera; vertical ones are left to the page container.
    @State private var dragAxis: Axis?
    @State private var isSearching = false

    var body: some View {
        let scene = app.wardrobe
        let focused = scene.focusedSpec

        ZStack {
            WardrobeRealityView(controller: scene)
                .simultaneousGesture(horizontalPan)
                .accessibilityElement()
                .accessibilityLabel("Walk-in wardrobe, \(scene.station.title)")
                .accessibilityHint("Use the actions rotor to open a cabinet or drawer, or to turn toward another wall.")
                .accessibilityActions {
                    ForEach(WardrobeLayout.all.filter { $0.wall == scene.station }) { spec in
                        Button("Open \(spec.title)") { scene.open(spec.id) }
                    }
                    ForEach(WardrobeWall.allCases.filter { $0 != scene.station }, id: \.self) { wall in
                        Button("Turn to \(wall.title)") { scene.go(to: wall) }
                    }
                }

            VStack(spacing: 0) {
                header
                    .opacity(focused == nil ? 1 : 0)
                    .offset(y: focused == nil ? 0 : -16)
                Spacer()
                bottomBar
                    .opacity(focused == nil ? 1 : 0)
                    .offset(y: focused == nil ? 0 : 30)
            }
            .allowsHitTesting(focused == nil)

            if let focused, !scene.isPlacing {
                GeometryReader { proxy in
                    let height = proxy.size.height * CGFloat(1 - WardrobeSceneController.focusVisibleFraction) + proxy.safeAreaInsets.bottom
                    VStack {
                        Spacer()
                        CompartmentPanel(spec: focused,
                                         items: items.filter { $0.compartmentID == focused.id },
                                         onClose: { scene.closeFocused() },
                                         onAdd: { app.startCapture(compartmentID: focused.id) },
                                         onSelect: { selectedItem = $0 })
                            .frame(height: height)
                    }
                    .ignoresSafeArea(edges: .bottom)
                }
                .id(focused.id)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(Motion.panel, value: focused?.id)
        .animation(Motion.panel, value: scene.isPlacing)
        .onAppear { pushItems() }
        .onChange(of: items.map(\.id)) { _, _ in pushItems() }
        .onChange(of: items.map(\.compartmentID)) { _, _ in pushItems() }
        .sheet(item: $selectedItem) { item in
            ItemDetailView(item: item)
                .presentationDetents([.large])
        }
        .sheet(isPresented: $isSearching) {
            SearchView { item in
                // Let the sheet finish sliding away before the camera starts moving.
                Task {
                    try? await Task.sleep(for: .milliseconds(350))
                    scene.reveal(item.compartmentID)
                }
            }
            .presentationDetents([.large])
        }
        .onAppear {
            scene.onItemTapped = { id in selectedItem = items.first { $0.id == id } }
        }
    }

    private func pushItems() {
        app.wardrobe.setItems(Dictionary(grouping: items, by: \.compartmentID))
    }

    // MARK: Chrome

    private var header: some View {
        ZStack {
            VStack(spacing: 4) {
                Text("Wardrobe")
                    .font(Typography.wardrobeTitle)
                    .tracking(1.2)
                    .foregroundStyle(Palette.walnut)
                Text(app.wardrobe.station.title)
                    .eyebrowStyle(Typography.wardrobeSubtitle)
                    .contentTransition(.opacity)
                    .animation(Motion.quick, value: app.wardrobe.station)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            HStack {
                GlassIconButton("magnifyingglass", size: 38, label: "Search") {
                    isSearching = true
                }
                .accessibilityHint("Find a piece in your collection by name, colour or category")
                Spacer()
                GlassCapsuleButton(title: "Saved Outfit") {
                    app.path.append(AppRoute.savedItems)
                }
            }
            .padding(.horizontal, 16)
        }
        .padding(.top, 6)
    }

    private var bottomBar: some View {
        VStack(spacing: 10) {
            StationIndicator(station: app.wardrobe.station) { app.wardrobe.go(to: $0) }
            AddPieceButton { app.startCapture(compartmentID: nil) }
            Button {
                app.showStudio()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "chevron.compact.up")
                        .font(.system(size: 16, weight: .regular))
                    Text("Outfit Studio")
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
            .accessibilityHint("Swipe up anywhere to open the outfit studio")
        }
        .padding(.bottom, 10)
    }

    // MARK: Gestures

    private var horizontalPan: some Gesture {
        DragGesture(minimumDistance: 14, coordinateSpace: .global)
            .onChanged { value in
                if dragAxis == nil {
                    dragAxis = abs(value.translation.width) > abs(value.translation.height) ? .horizontal : .vertical
                }
                if dragAxis == .horizontal {
                    app.wardrobe.beginPanIfNeeded()
                    app.wardrobe.updatePan(translation: value.translation.width)
                } else {
                    app.pageDragChanged(value.translation.height)
                }
            }
            .onEnded { value in
                if dragAxis == .horizontal {
                    app.wardrobe.endPan(predictedTranslation: value.predictedEndTranslation.width)
                } else {
                    app.pageDragEnded(translation: value.translation.height, predicted: value.predictedEndTranslation.height)
                }
                dragAxis = nil
            }
    }
}

/// Three dots naming the current viewpoint; tapping one walks the camera there.
struct StationIndicator: View {
    let station: WardrobeWall
    let onSelect: (WardrobeWall) -> Void

    var body: some View {
        HStack(spacing: 10) {
            ForEach(WardrobeWall.allCases, id: \.self) { wall in
                Button { onSelect(wall) } label: {
                    Capsule()
                        .fill(wall == station ? Palette.walnut : Palette.walnut.opacity(0.25))
                        .frame(width: wall == station ? 18 : 6, height: 6)
                        .padding(.vertical, 8)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(wall.title)
                .accessibilityAddTraits(wall == station ? .isSelected : [])
            }
        }
        .padding(.horizontal, 12)
        .glassEffect(.regular, in: .capsule)
        .animation(Motion.quick, value: station)
    }
}
