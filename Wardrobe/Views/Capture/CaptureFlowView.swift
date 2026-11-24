import AVFoundation
import PhotosUI
import SwiftData
import SwiftUI

/// Full-screen flow: native camera with a 1:1 viewfinder → analysis → Liquid Glass review bubble
/// → "Add to Collection".
struct CaptureFlowView: View {
    let request: CaptureRequest
    var onAdded: (ClothingItem) -> Void = { _ in }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(\.openURL) private var openURL
    @State private var camera = CameraModel()
    @State private var model: CaptureViewModel
    @State private var pickerItem: PhotosPickerItem?
    @State private var shutterFlash = false
    @State private var isChoosingStorage = false
    @Query private var items: [ClothingItem]
    @Namespace private var bubble

    init(request: CaptureRequest, onAdded: @escaping (ClothingItem) -> Void = { _ in }) {
        self.request = request
        self.onAdded = onAdded
        _model = State(initialValue: CaptureViewModel(request: request))
    }

    var body: some View {
        ZStack {
            background
            switch model.stage {
            case .camera:
                cameraStage
                    .transition(.opacity)
            case .processing, .review, .failed:
                reviewStage
                    .transition(.opacity.combined(with: .scale(scale: 0.98)))
            }
        }
        .animation(Motion.panel, value: model.stage)
        .task { await camera.start() }
        .onDisappear { camera.stop() }
        .onChange(of: pickerItem) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self) {
                    camera.stop()
                    await model.handlePhoto(data)
                }
                pickerItem = nil
            }
        }
        .statusBarHidden(model.stage == .camera)
    }

    private var background: some View {
        Group {
            if model.stage == .camera {
                LinearGradient(colors: [Color(red: 0.12, green: 0.09, blue: 0.07), Color(red: 0.07, green: 0.05, blue: 0.04)],
                               startPoint: .top, endPoint: .bottom)
            } else {
                LinearGradient(colors: [Palette.ivory, Palette.beige, Palette.greige], startPoint: .top, endPoint: .bottom)
            }
        }
        .ignoresSafeArea()
    }

    // MARK: - Camera

    private var cameraStage: some View {
        VStack(spacing: 0) {
            HStack {
                GlassIconButton("xmark", label: "Close") { dismiss() }
                Spacer()
                VStack(spacing: 2) {
                    Text("New Piece")
                        .font(.system(size: 17, weight: .regular))
                        .foregroundStyle(Palette.ivory)
                    Text(destinationLine)
                        .font(Typography.caption)
                        .tracking(1.2)
                        .textCase(.uppercase)
                        .foregroundStyle(Palette.mushroom)
                }
                Spacer()
                if camera.hasFlash {
                    GlassIconButton(camera.flash == .on ? "bolt.fill" : "bolt.slash.fill", label: "Flash") {
                        camera.flash = camera.flash == .on ? .off : .on
                    }
                } else {
                    Color.clear.frame(width: 44, height: 44)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)

            Spacer(minLength: 16)
            viewfinder
                .padding(.horizontal, 16)
            Text(viewfinderHint)
                .font(Typography.label)
                .foregroundStyle(Palette.mushroom)
                .multilineTextAlignment(.center)
                .padding(.top, 18)
                .padding(.horizontal, 32)
            Spacer(minLength: 16)

            HStack(alignment: .center) {
                PhotosPicker(selection: $pickerItem, matching: .images, photoLibrary: .shared()) {
                    Image(systemName: "photo.on.rectangle")
                        .font(.system(size: 19, weight: .regular))
                        .foregroundStyle(Palette.ivory)
                        .frame(width: 54, height: 54)
                        .glassEffect(.regular.interactive(), in: .circle)
                }
                .accessibilityLabel("Choose from Photos")
                Spacer()
                shutterButton
                Spacer()
                Color.clear.frame(width: 54, height: 54)
            }
            .padding(.horizontal, 36)
            .padding(.bottom, 24)
        }
    }

    private var destinationLine: String {
        if model.isCompartmentFixed, let spec = model.compartment { return spec.category.title }
        return "Wardrobe"
    }

    private var viewfinderHint: String {
        switch camera.status {
        case .denied: return "Camera access is off. Allow it in Settings, or choose a photo from your library."
        case .unavailable: return "No camera is available on this device. Choose a photo from your library."
        default: return "Lay the piece flat or hang it against a plain wall, centred in the frame."
        }
    }

    private var viewfinder: some View {
        GeometryReader { proxy in
            let side = proxy.size.width
            ZStack {
                if camera.status == .running {
                    CameraPreview(session: camera.manager.session)
                } else {
                    Rectangle().fill(Color(red: 0.16, green: 0.12, blue: 0.1))
                    VStack(spacing: 12) {
                        Image(systemName: camera.status == .denied ? "lock" : "camera.aperture")
                            .font(.system(size: 34, weight: .ultraLight))
                        if camera.status == .denied {
                            Button("Open Settings") {
                                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                            }
                            .font(Typography.label)
                            .buttonStyle(.glass)
                        } else if camera.status == .requesting || camera.status == .idle {
                            ProgressView().tint(Palette.mushroom)
                        }
                    }
                    .foregroundStyle(Palette.mushroom)
                }
                ViewfinderCorners()
                    .stroke(Palette.ivory.opacity(0.85), style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    .padding(14)
                if shutterFlash {
                    Color.white.opacity(0.85)
                }
            }
            .frame(width: side, height: side)
            .clipShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
            .matchedGeometryEffect(id: "photo", in: bubble)
        }
        .aspectRatio(1, contentMode: .fit)
    }

    private var shutterButton: some View {
        Button {
            Task { await takePhoto() }
        } label: {
            ZStack {
                Circle().strokeBorder(Palette.ivory, lineWidth: 3).frame(width: 78, height: 78)
                Circle().fill(Palette.ivory).frame(width: 64, height: 64)
                    .scaleEffect(camera.isCapturing ? 0.86 : 1)
            }
        }
        .buttonStyle(.plain)
        .disabled(camera.status != .running || camera.isCapturing)
        .opacity(camera.status == .running ? 1 : 0.35)
        .accessibilityLabel("Take photo")
        .sensoryFeedback(.impact(weight: .medium), trigger: camera.isCapturing) { _, new in new }
    }

    private func takePhoto() async {
        withAnimation(.easeOut(duration: 0.08)) { shutterFlash = true }
        let data = await camera.capture()
        withAnimation(.easeIn(duration: 0.25)) { shutterFlash = false }
        guard let data else { return }
        camera.stop()
        await model.handlePhoto(data)
    }

    // MARK: - Review

    private var reviewStage: some View {
        VStack(spacing: 0) {
            HStack {
                GlassIconButton("xmark", label: "Cancel") { dismiss() }
                Spacer()
                Text(model.stage == .review ? "Review" : "Analysing")
                    .font(.system(size: 17, weight: .regular))
                    .foregroundStyle(Palette.walnut)
                    .contentTransition(.opacity)
                Spacer()
                Color.clear.frame(width: 44, height: 44)
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)

            Spacer(minLength: 12)
            glassBubble
                .padding(.horizontal, 28)
            Spacer(minLength: 12)

            details
                .padding(.horizontal, 24)

            HStack(spacing: 12) {
                Button {
                    model.retake()
                    Task { await camera.start() }
                } label: {
                    Text("Retake")
                        .font(.system(size: 16, weight: .medium))
                        .frame(maxWidth: .infinity)
                        .frame(height: 50)
                }
                .buttonStyle(.glass)
                .tint(Palette.walnut)

                Button {
                    guard let item = model.save(in: modelContext) else { return }
                    Haptics.success()
                    onAdded(item)
                    dismiss()
                } label: {
                    Text("Add to Collection")
                        .font(.system(size: 16, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .frame(height: 50)
                }
                .buttonStyle(.glassProminent)
                .tint(Palette.walnut)
                .disabled(model.stage != .review)
            }
            .padding(.horizontal, 20)
            .padding(.top, 22)
            .padding(.bottom, 16)
        }
    }

    /// The captured piece, framed 1:1 inside a rounded Liquid Glass bubble.
    private var glassBubble: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 30, style: .continuous)
                .fill(LinearGradient(colors: [Palette.ivory, Palette.beige], startPoint: .topLeading, endPoint: .bottomTrailing))
            if let image = model.displayImage ?? model.squarePreview {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .padding(model.displayImage != nil && (model.result?.hasCutout ?? false) ? 26 : 0)
                    .transition(.opacity)
            }
            if model.stage == .processing {
                AnalysisShimmer()
            }
            if model.stage == .failed {
                VStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle")
                        .font(.system(size: 28, weight: .light))
                    Text("This photo couldn't be read. Try again.")
                        .font(Typography.label)
                }
                .foregroundStyle(Palette.walnut)
                .padding()
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
        .matchedGeometryEffect(id: "photo", in: bubble)
        .padding(12)
        .glassEffect(.regular.tint(Palette.ivory.opacity(0.25)), in: RoundedRectangle(cornerRadius: 42, style: .continuous))
        .shadow(color: Palette.walnut.opacity(0.18), radius: 24, y: 12)
        .animation(.smooth, value: model.displayImage)
    }

    private var details: some View {
        VStack(spacing: 14) {
            if let result = model.result, let family = model.colorFamily {
                HStack(spacing: 10) {
                    ColorChoiceButton(family: family, hex: model.colorHex,
                                      secondary: result.color.secondaryFamily,
                                      detected: result.color.family,
                                      isManual: model.isColorManual) { model.chooseColor($0) }
                    Spacer()
                    if let label = result.label {
                        Text(label)
                            .font(Typography.label)
                            .foregroundStyle(Palette.textSecondary)
                            .lineLimit(1)
                    }
                }
                .transition(.opacity)
            } else {
                HStack(spacing: 10) {
                    ProgressView().tint(Palette.taupe)
                    Text(model.stage == .failed ? "Analysis failed" : "Detecting the dominant colour…")
                        .font(Typography.body)
                        .foregroundStyle(Palette.textSecondary)
                    Spacer()
                }
            }

            if !model.isCompartmentFixed {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Category").eyebrowStyle()
                    CategoryPicker(selection: model.category) { model.selectCategory($0) }
                }
            }

            storageRow

            TextField("Name", text: $model.name,
                      prompt: Text(namePlaceholder).foregroundStyle(Palette.taupe))
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(Palette.walnut)
                .submitLabel(.done)
                .padding(.horizontal, 14)
                .frame(height: 44)
                .background(CardBackground(cornerRadius: 14))
                .accessibilityLabel("Name, optional")
        }
        .animation(Motion.content, value: model.result?.color)
    }

    private var namePlaceholder: String {
        if let label = model.result?.label { return "Name (optional) — e.g. \(label)" }
        return "Name (optional)"
    }

    /// The exact cabinet or drawer the piece goes to; opens a small popover with the
    /// compartments that suit the category.
    private var storageRow: some View {
        Button {
            Haptics.select()
            isChoosingStorage = true
        } label: {
            HStack(spacing: 12) {
                if let spec = model.compartment {
                    Image(systemName: spec.isDrawer ? "archivebox" : "cabinet")
                        .font(.system(size: 17, weight: .regular))
                        .frame(width: 34, height: 34)
                        .background(Circle().fill(Palette.beige))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Goes to").eyebrowStyle()
                        Text(spec.title)
                            .font(.system(size: 16, weight: .medium))
                            .contentTransition(.opacity)
                    }
                    Spacer(minLength: 8)
                    Text(spec.wall.title)
                        .font(Typography.caption)
                        .foregroundStyle(Palette.textSecondary)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Palette.taupe)
                }
            }
            .foregroundStyle(Palette.walnut)
            .padding(.horizontal, 12)
            .frame(height: 54)
            .background(CardBackground(cornerRadius: 16))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Storage location: \(model.compartment?.title ?? "")")
        .accessibilityHint("Choose the cabinet or drawer this piece is stored in")
        .popover(isPresented: $isChoosingStorage, arrowEdge: .bottom) {
            StoragePickerPopover(compartments: model.availableCompartments,
                                 selectedID: model.compartmentID,
                                 counts: compartmentCounts) { id in
                withAnimation(Motion.quick) { model.selectCompartment(id) }
                Haptics.select()
                isChoosingStorage = false
            }
            .presentationCompactAdaptation(.popover)
        }
    }

    private var compartmentCounts: [String: Int] {
        Dictionary(grouping: items, by: \.compartmentID).mapValues(\.count)
    }
}

/// Horizontally scrolling category chips.
struct CategoryPicker: View {
    let selection: ClothingCategory
    let onSelect: (ClothingCategory) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(ClothingCategory.allCases) { category in
                    let selected = category == selection
                    Button {
                        Haptics.select()
                        onSelect(category)
                    } label: {
                        HStack(spacing: 6) {
                            CategoryIcon(glyph: category.glyph, size: 14, weight: .regular)
                            Text(category.title).font(Typography.label)
                        }
                        .foregroundStyle(selected ? Palette.ivory : Palette.walnut)
                        .padding(.horizontal, 12)
                        .frame(height: 34)
                        .background(Capsule().fill(selected ? Palette.walnut : Palette.ivory.opacity(0.6)))
                        .overlay(Capsule().strokeBorder(Palette.hairline, lineWidth: selected ? 0 : 0.5))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            .padding(.vertical, 2)
        }
        .scrollClipDisabled()
    }
}

/// Viewfinder corner guides.
struct ViewfinderCorners: Shape {
    func path(in rect: CGRect) -> Path {
        let length = min(rect.width, rect.height) * 0.09
        var path = Path()
        let corners: [(CGPoint, CGFloat, CGFloat)] = [
            (CGPoint(x: rect.minX, y: rect.minY), 1, 1), (CGPoint(x: rect.maxX, y: rect.minY), -1, 1),
            (CGPoint(x: rect.minX, y: rect.maxY), 1, -1), (CGPoint(x: rect.maxX, y: rect.maxY), -1, -1)
        ]
        for (point, dx, dy) in corners {
            path.move(to: CGPoint(x: point.x, y: point.y + dy * length))
            path.addLine(to: point)
            path.addLine(to: CGPoint(x: point.x + dx * length, y: point.y))
        }
        return path
    }
}

/// Soft light sweep over the photo while Vision analyses it.
struct AnalysisShimmer: View {
    @State private var phase: CGFloat = -1

    var body: some View {
        GeometryReader { proxy in
            LinearGradient(colors: [.clear, Palette.ivory.opacity(0.55), .clear], startPoint: .leading, endPoint: .trailing)
                .frame(width: proxy.size.width * 0.6)
                .offset(x: phase * proxy.size.width)
                .blendMode(.plusLighter)
        }
        .allowsHitTesting(false)
        .onAppear {
            withAnimation(.easeInOut(duration: 1.3).repeatForever(autoreverses: false)) { phase = 1.4 }
        }
    }
}

/// Small popover listing the cabinets and drawers that suit a category, grouped by wall.
struct StoragePickerPopover: View {
    let compartments: [CompartmentSpec]
    let selectedID: String
    let counts: [String: Int]
    let onSelect: (String) -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                ForEach(WardrobeWall.displayOrder, id: \.self) { wall in
                    let inWall = compartments.filter { $0.wall == wall }
                    if !inWall.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(wall.title).eyebrowStyle().padding(.leading, 8)
                            ForEach(inWall) { spec in row(spec) }
                        }
                    }
                }
            }
            .padding(12)
        }
        .frame(width: 300)
        .frame(maxHeight: 400)
        .fixedSize(horizontal: false, vertical: true)
        .presentationBackground(Palette.ivory.opacity(0.85))
    }

    private func row(_ spec: CompartmentSpec) -> some View {
        let selected = spec.id == selectedID
        let count = counts[spec.id] ?? 0
        return Button { onSelect(spec.id) } label: {
            HStack(spacing: 10) {
                Image(systemName: spec.isDrawer ? "archivebox" : "cabinet")
                    .font(.system(size: 15, weight: .regular))
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(selected ? Palette.walnut : Palette.beige))
                    .foregroundStyle(selected ? Palette.ivory : Palette.walnut)
                VStack(alignment: .leading, spacing: 1) {
                    Text(spec.title)
                        .font(.system(size: 15, weight: selected ? .semibold : .regular))
                        .foregroundStyle(Palette.walnut)
                    Text(count == 0 ? "Empty" : (count == 1 ? "1 piece" : "\(count) pieces"))
                        .font(Typography.caption)
                        .foregroundStyle(Palette.textSecondary)
                }
                Spacer(minLength: 6)
                if selected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Palette.walnut)
                }
            }
            .padding(.horizontal, 8)
            .frame(height: 46)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(selected ? Palette.beige.opacity(0.9) : .clear))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

extension WardrobeWall {
    /// Main wall first, then the wings.
    static let displayOrder: [WardrobeWall] = [.back, .left, .right]
}
