import Foundation
import Observation
import RealityKit
import simd
import SwiftUI

/// A camera placement: position plus yaw/pitch (radians) and horizontal field of view (degrees).
nonisolated struct CameraPose {
    var position: SIMD3<Float>
    var yaw: Float
    var pitch: Float
    var fov: Float

    var forward: SIMD3<Float> {
        SIMD3(-sin(yaw) * cos(pitch), sin(pitch), -cos(yaw) * cos(pitch))
    }

    var orientation: simd_quatf {
        simd_quatf(angle: yaw, axis: [0, 1, 0]) * simd_quatf(angle: pitch, axis: [1, 0, 0])
    }

    static func mix(_ a: CameraPose, _ b: CameraPose, _ t: Float) -> CameraPose {
        var dyaw = b.yaw - a.yaw
        while dyaw > .pi { dyaw -= 2 * .pi }
        while dyaw < -.pi { dyaw += 2 * .pi }
        return CameraPose(position: simd_mix(a.position, b.position, SIMD3(repeating: t)),
                          yaw: a.yaw + dyaw * t,
                          pitch: a.pitch + (b.pitch - a.pitch) * t,
                          fov: a.fov + (b.fov - a.fov) * t)
    }
}

/// Drives the 3D walk-in wardrobe: builds the scene, walks the camera between viewpoints,
/// opens doors and drawers on their real pivots, lights the open compartment and feeds the
/// motion-blur post-process.
@MainActor
@Observable
final class WardrobeSceneController {
    // MARK: Observable state for SwiftUI
    private(set) var isReady = false
    private(set) var focusedCompartmentID: String?
    /// True once the camera has (almost) arrived at the focused compartment.
    private(set) var isFocusSettled = false
    private(set) var station: WardrobeWall = .back
    /// True while a newly added piece is being shown flying into its compartment (the focus panel
    /// stays hidden and the compartment closes again by itself).
    private(set) var isPlacing = false

    /// Called when the user taps a clothing card inside an open compartment.
    @ObservationIgnored var onItemTapped: ((UUID) -> Void)?

    // MARK: Scene
    @ObservationIgnored let root = Entity()
    @ObservationIgnored private let camera = PerspectiveCamera()
    @ObservationIgnored private var nodes: [String: CompartmentNode] = [:]
    @ObservationIgnored private var animating: Set<String> = []
    @ObservationIgnored private var lights: RoomBuilder.Lights?
    @ObservationIgnored private var display: InteriorDisplay?
    @ObservationIgnored private var itemsByCompartment: [String: [ClothingItem]] = [:]
    @ObservationIgnored var updateSubscription: EventSubscription?
    @ObservationIgnored private var loadTask: Task<Void, Never>?

    // MARK: Camera rig
    @ObservationIgnored let blurState: MotionBlurState
    @ObservationIgnored let blurRenderer: MotionBlurRenderer
    @ObservationIgnored var viewSize: CGSize = CGSize(width: 402, height: 874)
    @ObservationIgnored private var pan = SpringValue(0, response: 0.7, dampingFraction: 0.92)
    // Critically damped: the camera eases in and out without overshooting the framing.
    @ObservationIgnored private var focus = SpringValue(0, response: 0.75, dampingFraction: 1)
    @ObservationIgnored private var interiorLevel = SpringValue(0, response: 0.5, dampingFraction: 1)
    @ObservationIgnored private var focusPose: CameraPose?
    /// When the focus target changes while already focused, the camera glides from here.
    @ObservationIgnored private var retargetFrom: CameraPose?
    @ObservationIgnored private var retarget = SpringValue(1, response: 0.7, dampingFraction: 1)
    @ObservationIgnored private var lastFocusPose: CameraPose?
    @ObservationIgnored private var isDragging = false
    @ObservationIgnored private var dragStartPan: Float = 0
    @ObservationIgnored private var lastPose: CameraPose?
    @ObservationIgnored private var idleTime: Float = 0
    @ObservationIgnored private var interiorLightTarget: SIMD3<Float>?
    @ObservationIgnored private var placement: Placement?

    /// Viewpoints: left wing, main wall (the reference composition), right wing.
    private static let stations: [CameraPose] = [
        CameraPose(position: [0.95, 1.3, 2.05], yaw: 0.9, pitch: 0.0, fov: 60),
        CameraPose(position: [0, 1.28, 3.0], yaw: 0, pitch: 0.02, fov: 50),
        CameraPose(position: [-0.95, 1.3, 2.05], yaw: -0.9, pitch: 0.0, fov: 60)
    ]

    init() {
        let state = MotionBlurState()
        blurState = state
        blurRenderer = MotionBlurRenderer(state: state)
        root.name = "wardrobe-root"
        camera.name = "camera"
        camera.camera.near = 0.02
        camera.camera.far = 40
        // Vertical orientation: RealityView's gesture ray casting assumes it, so taps land where expected.
        camera.camera.fieldOfViewOrientation = .vertical
        root.addChild(camera)
        applyCamera(Self.stations[1])
    }

    // MARK: - Loading

    func load() async {
        if isReady { return }
        if let loadTask { await loadTask.value; return }
        let task = Task { @MainActor in
            Diagnostics.log("wardrobe: load start")
            SceneComponents.register()
            let materials = await SceneMaterials.load()
            Diagnostics.log("wardrobe: materials ready")
            let room = RoomBuilder(materials: materials)
            root.addChild(room.buildShell())
            let cabinets = CabinetBuilder(materials: materials)
            for run in WardrobeLayout.runs {
                let output = cabinets.build(run: run)
                root.addChild(output.entity)
                for node in output.nodes { nodes[node.spec.id] = node }
            }
            lights = room.buildLights(into: root)
            display = InteriorDisplay(materials: materials)
            Diagnostics.log("wardrobe: geometry built (\(nodes.count) compartments)")

            let environment = await SceneMaterials.environment()
            Diagnostics.log("wardrobe: environment \(environment == nil ? "unavailable" : "ready")")
            if let environment {
                let ibl = Entity()
                ibl.name = "ibl"
                ibl.components.set(ImageBasedLightComponent(source: .single(environment), intensityExponent: 1.1))
                root.addChild(ibl)
                root.applyImageBasedLight(from: ibl)
            }
            isReady = true
            Diagnostics.log("wardrobe: ready")
        }
        loadTask = task
        await task.value
    }

    // MARK: - Items

    /// Supplies the current clothing items grouped by compartment; refreshes what is visible.
    func setItems(_ grouped: [String: [ClothingItem]]) {
        itemsByCompartment = grouped
        if let id = focusedCompartmentID, let node = nodes[id] { refreshContents(of: node) }
    }

    private func refreshContents(of node: CompartmentNode) {
        // Snapshot the models now (synchronously) — the populate below suspends.
        let visuals = visuals(for: node.spec.id)
        Task { await display?.populate(node, with: visuals) }
    }

    private func visuals(for compartmentID: String, including extra: ItemVisual? = nil) -> [ItemVisual] {
        var visuals = (itemsByCompartment[compartmentID] ?? []).map(\.visual)
        if let extra, !visuals.contains(extra) { visuals.insert(extra, at: 0) }
        return visuals
    }

    // MARK: - Interaction

    func handleTap(on entity: Entity) {
        guard isReady else { return }
        // Touching the scene during a placement keeps the compartment open for a closer look.
        if placement != nil { completePlacement(keepOpen: true) }
        if let (_, card) = entity.firstAncestor(with: ClothingCardComponent.self) {
            Haptics.select()
            onItemTapped?(card.itemID)
            return
        }
        if let (_, compartment) = entity.firstAncestor(with: CompartmentComponent.self) {
            guard compartment.compartmentID != focusedCompartmentID else { return }
            open(compartment.compartmentID)
        }
    }

    func open(_ id: String, populate: Bool = true, framing visibleFraction: Float = WardrobeSceneController.focusVisibleFraction) {
        guard let node = nodes[id] else { return }
        if let current = focusedCompartmentID, current != id, let previous = nodes[current] {
            previous.open.target = 0
            animating.insert(current)
        }
        focusedCompartmentID = id
        isFocusSettled = false
        retargetFocus(to: makeFocusPose(for: node, visibleFraction: visibleFraction))
        focus.target = 1
        node.open.target = 1
        animating.insert(id)
        interiorLevel.target = 1
        // Above the pulled-out drawer, or high inside the cavity like an integrated LED. The light
        // glides there (see tick) instead of jumping when moving between compartments.
        let lightTarget = node.spec.isDrawer
            ? node.worldInteriorCenter + [0, 0.42, 0] + node.worldNormal * 0.1
            : node.worldInteriorCenter + node.worldNormal * 0.18 + [0, node.spec.height * 0.3, 0]
        if interiorLightTarget == nil || interiorLevel.value < 0.05 { lights?.interior.position = lightTarget }
        interiorLightTarget = lightTarget
        Haptics.open()
        if populate { refreshContents(of: node) }
    }

    /// Sets a new focus framing. If the camera is already (partly) focused, it glides from the
    /// framing it is showing now instead of jumping.
    func retargetFocus(to pose: CameraPose) {
        if focus.value > 0.01, let current = effectiveFocusTarget() {
            retargetFrom = current
            retarget.snap(to: 0)
            retarget.target = 1
        } else {
            retargetFrom = nil
            retarget.snap(to: 1)
        }
        focusPose = pose
        lastFocusPose = pose
    }

    private func effectiveFocusTarget() -> CameraPose? {
        guard let target = focusPose ?? lastFocusPose else { return nil }
        guard let from = retargetFrom else { return target }
        return CameraPose.mix(from, target, min(max(retarget.value, 0), 1))
    }

    /// Turns toward a compartment's wall and opens it (search results, "show in wardrobe").
    func reveal(_ id: String) {
        guard isReady, let spec = WardrobeLayout.compartment(id) else { return }
        if placement != nil { completePlacement(keepOpen: false) }
        pan.target = Self.panValue(for: spec.wall)
        if focusedCompartmentID != id { open(id) }
    }

    private static func panValue(for wall: WardrobeWall) -> Float {
        switch wall {
        case .left: -1
        case .back: 0
        case .right: 1
        }
    }

    func closeFocused() {
        if placement != nil { completePlacement(keepOpen: false) }
        guard let id = focusedCompartmentID, let node = nodes[id] else { return }
        node.open.target = 0
        animating.insert(id)
        focus.target = 0
        interiorLevel.target = 0
        focusedCompartmentID = nil
        isFocusSettled = false
        Haptics.close()
    }

    var focusedSpec: CompartmentSpec? {
        focusedCompartmentID.flatMap(WardrobeLayout.compartment)
    }

    // MARK: Horizontal navigation (drag the scene: finger right reveals the left wing)

    func beginPan() {
        guard focusedCompartmentID == nil else { return }
        isDragging = true
        dragStartPan = pan.target.rounded()
        pan.velocity = 0
    }

    func beginPanIfNeeded() {
        if !isDragging { beginPan() }
    }

    func updatePan(translation: CGFloat) {
        guard isDragging else { return }
        let width = Float(max(viewSize.width, 1))
        var value = dragStartPan - Float(translation) / (width * 1.05)
        // Rubber band past the outer viewpoints.
        if value > 1 { value = 1 + (value - 1) * 0.28 }
        if value < -1 { value = -1 + (value + 1) * 0.28 }
        let previous = pan.value
        pan.value = value
        pan.target = value
        pan.velocity = (value - previous) * 60
    }

    func endPan(predictedTranslation: CGFloat) {
        guard isDragging else { return }
        isDragging = false
        let width = Float(max(viewSize.width, 1))
        let projected = dragStartPan - Float(predictedTranslation) / (width * 1.05)
        var target = projected.rounded()
        target = min(max(target, dragStartPan - 1), dragStartPan + 1)
        target = min(max(target, -1), 1)
        if target != dragStartPan { Haptics.step() }
        pan.target = target
    }

    /// Programmatic navigation (e.g. accessibility actions).
    func go(to wall: WardrobeWall) {
        guard focusedCompartmentID == nil else { return }
        let target = Self.panValue(for: wall)
        if target != pan.target { Haptics.step() }
        pan.target = target
    }

    // MARK: - Frame update

    @ObservationIgnored private var loggedFirstFrame = false

    func tick(_ dt: Float) {
        if !loggedFirstFrame {
            loggedFirstFrame = true
            Diagnostics.log("wardrobe: first frame")
        }
        guard dt > 0 else { return }
        if !isDragging { pan.update(dt) }
        focus.update(dt)
        interiorLevel.update(dt)
        if retargetFrom != nil {
            retarget.update(dt)
            if retarget.isSettled { retargetFrom = nil }
        }

        for id in animating {
            guard let node = nodes[id] else { continue }
            let wasOpen = node.open.value > 0.02
            node.open.update(dt)
            node.apply()
            if node.open.isSettled {
                animating.remove(id)
                if wasOpen && node.open.target == 0 {
                    node.contentAnchor.children.removeAll()
                    node.displayedSignature = []
                }
            }
        }

        if let lights {
            let f = smooth(focus.value)
            lights.main.light.intensity = 17000 * (1 - 0.22 * f)
            lights.fill.light.intensity = 7500 * (1 - 0.3 * f)
            lights.interior.light.intensity = 1000 * interiorLevel.value
            if let target = interiorLightTarget {
                let k = 1 - exp(-dt * 9)
                lights.interior.position += (target - lights.interior.position) * k
            }
        }

        let pose = currentPose()
        applyCamera(pose)
        updateMotionBlur(pose, dt: dt)
        updatePlacement(dt)

        if focusedCompartmentID != nil, !isFocusSettled, focus.value > 0.9 {
            isFocusSettled = true
        }
        let newStation: WardrobeWall = pan.target < -0.5 ? .left : (pan.target > 0.5 ? .right : .back)
        if newStation != station { station = newStation }
    }

    private func smooth(_ t: Float) -> Float {
        let c = min(max(t, 0), 1)
        return c * c * (3 - 2 * c)
    }

    private func stationPose(_ s: Float) -> CameraPose {
        let stations = Self.stations
        let clamped = min(max(s, -1), 1)
        let index = clamped + 1                        // 0…2
        let lower = min(Int(index.rounded(.down)), 1)
        let t = index - Float(lower)
        var pose = CameraPose.mix(stations[lower], stations[lower + 1], t)
        // Step back slightly while turning between viewpoints, like walking around the room.
        pose.position.z += sin(t * .pi) * 0.22
        // Rubber band overshoot keeps turning a little.
        if s > 1 { pose.yaw -= (s - 1) * 0.9 }
        if s < -1 { pose.yaw -= (s + 1) * 0.9 }
        return pose
    }

    private func currentPose() -> CameraPose {
        let base = stationPose(pan.value)
        guard let target = effectiveFocusTarget() else { return base }
        // The critically damped spring already eases in and out; a second easing curve on top
        // made the camera hesitate before moving.
        let t = min(max(focus.value, 0), 1)
        if t <= 0.0001 { return base }
        return CameraPose.mix(base, target, t)
    }

    private func applyCamera(_ pose: CameraPose) {
        camera.position = pose.position
        camera.orientation = pose.orientation
        camera.camera.fieldOfViewInDegrees = Self.verticalFOV(horizontal: pose.fov, size: viewSize)
    }

    /// Poses are authored with a horizontal FOV so framing is consistent across iPhone widths.
    static func verticalFOV(horizontal degrees: Float, size: CGSize) -> Float {
        let aspect = Float(size.width / max(size.height, 1))
        let half = tan(degrees * .pi / 360)
        return 2 * atan(half / max(aspect, 0.1)) * 180 / .pi
    }

    private func updateMotionBlur(_ pose: CameraPose, dt: Float) {
        defer { lastPose = pose }
        guard let last = lastPose else { return }
        let exposure: Float = 0.016
        let hfov = pose.fov * .pi / 180
        let aspect = Float(viewSize.width / max(viewSize.height, 1))
        let vfov = 2 * atan(tan(hfov / 2) / max(aspect, 0.1))
        var dyaw = pose.yaw - last.yaw
        while dyaw > .pi { dyaw -= 2 * .pi }
        while dyaw < -.pi { dyaw += 2 * .pi }
        let yawRate = dyaw / dt, pitchRate = (pose.pitch - last.pitch) / dt
        let velocity = (pose.position - last.position) / dt
        let forward = pose.forward
        let right = simd_normalize(simd_cross(forward, [0, 1, 0]))
        let lateral = simd_dot(velocity, right), along = simd_dot(velocity, forward)
        var blurX = yawRate * exposure / hfov + lateral * exposure / (2.6 * 2 * tan(hfov / 2))
        var blurY = -pitchRate * exposure / vfov
        var zoom = along * exposure / 2.2
        blurX = min(max(blurX, -0.03), 0.03)
        blurY = min(max(blurY, -0.02), 0.02)
        zoom = min(max(zoom, -0.05), 0.05)
        if abs(blurX) < 0.0012 { blurX = 0 }
        if abs(blurY) < 0.0012 { blurY = 0 }
        if abs(zoom) < 0.002 { zoom = 0 }
        blurState.set(velocity: [blurX, blurY], zoom: zoom)
    }

    // MARK: - Focus framing

    /// Screen height fraction (from the top) kept clear for the 3D compartment above the focus panel.
    nonisolated static let focusVisibleFraction: Float = 0.6

    /// Frames the open compartment in the upper part of the screen (the focus panel covers the bottom):
    /// level with doors, looking down into low drawers and slightly up into high ones.
    private func makeFocusPose(for node: CompartmentNode, visibleFraction: Float = focusVisibleFraction) -> CameraPose {
        let spec = node.spec
        let fov: Float = 54
        let tanH = tan(fov * .pi / 360)
        let aspect = Float(viewSize.width / max(viewSize.height, 1))
        let tanV = tanH / max(aspect, 0.2)
        // Where the subject should sit on screen: centre of the visible band, in NDC (+1 = top).
        let visible = visibleFraction
        let subjectNDC: Float = 1 - visible
        let alpha = atan(subjectNDC * tanV)
        // Angular room above the subject centre (to the top edge) is the tight side of the band.
        let roomAbove = atan(tanV) - alpha
        let roomSide = atan(tanH)

        let target: SIMD3<Float>
        let viewPitch: Float   // pitch of the line from camera to target
        let distance: Float
        if spec.isDrawer {
            // Look down into the pulled-out drawer (≈50°); near the ceiling the clamp below flattens it.
            target = node.worldPoint([spec.width / 2, 0.06, node.slideDistance - 0.26])
            viewPitch = -0.88
            let needW = spec.width * 1.25
            distance = max((needW / 2) / tan(roomSide * 0.9), 0.95)
        } else {
            target = node.worldFrontCenter + node.worldNormal * 0.02
            viewPitch = -0.06
            let swing: Float = { if case .doubleDoor = spec.kind { return 1.3 }; return 1.75 }()
            let needW = spec.width * swing
            let needH = spec.height * 1.08
            distance = max((needW / 2) / tan(roomSide * 0.9), (needH / 2) / tan(roomAbove * 0.86), 1.0)
        }

        let maxDistance: Float = spec.wall == .back ? 3.6 : 2.8
        let d = min(distance, maxDistance)
        // Facing the run, with the line of sight tilted by `viewPitch`.
        let normal = node.worldNormal
        let horizontal = SIMD3<Float>(normal.x, 0, normal.z)
        let back = simd_normalize(horizontal) * cos(viewPitch) + SIMD3<Float>(0, -sin(viewPitch), 0)
        var eye = target + back * d
        eye.y = min(max(eye.y, 0.55), 2.6)

        let toTarget = target - eye
        let yaw = atan2(-toTarget.x, -toTarget.z)
        let pitchToTarget = atan2(toTarget.y, simd_length(SIMD2(toTarget.x, toTarget.z)))
        return CameraPose(position: eye, yaw: yaw, pitch: pitchToTarget - alpha, fov: fov)
    }
}

// MARK: - New piece placement

/// A newly added piece travelling from in front of the camera into its exact spot in a compartment.
struct Placement {
    let itemID: UUID
    let compartmentID: String
    /// Close the compartment and return to the wall once the piece has landed.
    var autoClose: Bool
    var elapsed: Float = 0
    /// The compartment contents (including the new card) have been built.
    var isPopulated = false
    var card: Entity?
    /// The card's resting transform in its parent, where the flight ends.
    var restingLocal: Transform?
    /// Flight start, relative to the camera (so it stays centred on screen while the camera moves).
    var start: Transform?
    var flightStart: Float?
    var landedAt: Float?
}

extension WardrobeSceneController {
    static let placementFlight: Float = 0.8
    static let placementHold: Float = 0.75

    /// Shows a freshly saved piece going into its compartment: the camera turns to the wall, the
    /// door or drawer opens, the piece flies to its real slot, and (unless the compartment was
    /// already open) everything closes again.
    func playPlacement(of visual: ItemVisual, in compartmentID: String) async {
        guard isReady, let node = nodes[compartmentID], let spec = WardrobeLayout.compartment(compartmentID) else { return }
        if placement != nil { completePlacement(keepOpen: false) }
        let alreadyOpen = focusedCompartmentID == compartmentID
        placement = Placement(itemID: visual.id, compartmentID: compartmentID, autoClose: !alreadyOpen)
        isPlacing = !alreadyOpen
        if !alreadyOpen {
            pan.target = Self.panValue(for: spec.wall)
            // No panel covers the screen during the placement, so frame the compartment centrally.
            open(compartmentID, populate: false, framing: 0.9)
        }
        await display?.populate(node, with: visuals(for: compartmentID, including: visual))
        if placement?.itemID == visual.id { placement?.isPopulated = true }
    }

    /// Ends the placement now, leaving the card in its slot.
    func completePlacement(keepOpen: Bool) {
        guard let p = placement else { return }
        placement = nil
        isPlacing = false
        if keepOpen, p.autoClose, focusedCompartmentID == p.compartmentID, let node = nodes[p.compartmentID] {
            // The focus panel is about to appear: move to the regular framing above it.
            retargetFocus(to: makeFocusPose(for: node))
        }
        if let card = p.card, let resting = p.restingLocal {
            card.transform = resting
            card.components.remove(OpacityComponent.self)
        }
        if !keepOpen, p.autoClose, focusedCompartmentID == p.compartmentID { closeFocused() }
    }

    func updatePlacement(_ dt: Float) {
        guard var p = placement else { return }
        p.elapsed += dt
        placement = p
        guard p.isPopulated, let node = nodes[p.compartmentID] else {
            if p.elapsed > 4 { completePlacement(keepOpen: false) }
            return
        }

        // The compartment may be rebuilt while we fly (items refreshed); always follow the live card.
        if p.card == nil || p.card?.parent == nil {
            guard let card = node.contentAnchor.findEntity(named: "card.\(p.itemID.uuidString)") else {
                // Nothing to show (e.g. the image could not be decoded): just finish.
                completePlacement(keepOpen: false)
                return
            }
            p.card = card
            p.restingLocal = card.transform
            if p.landedAt == nil { card.components.set(OpacityComponent(opacity: 0)) }
        }
        guard let card = p.card, let resting = p.restingLocal, let parent = card.parent else { return }

        // Launch once the door or drawer has started to open.
        if p.flightStart == nil {
            let opened = node.open.value
            guard p.elapsed > 0.12, opened > 0.45 || !p.autoClose || p.elapsed > 0.9 else { placement = p; return }
            p.flightStart = p.elapsed
            p.start = flightStartTransform(endingAt: resting, in: parent)
        }

        if p.landedAt == nil, let start = p.start, let begin = p.flightStart {
            let t = min((p.elapsed - begin) / Self.placementFlight, 1)
            let e = Self.easeInOut(t)
            let end = Transform(matrix: parent.transformMatrix(relativeTo: nil) * resting.matrix)
            let start = Transform(matrix: camera.transformMatrix(relativeTo: nil) * start.matrix)
            // A gentle arc, as if the piece were being laid in by hand.
            let lift = sin(e * .pi) * 0.07
            var world = Transform()
            world.translation = simd_mix(start.translation, end.translation, SIMD3(repeating: e)) + [0, lift, 0]
            world.rotation = simd_slerp(start.rotation, end.rotation, e)
            world.scale = simd_mix(start.scale, end.scale, SIMD3(repeating: e))
            card.setTransformMatrix(world.matrix, relativeTo: nil)
            card.components.set(OpacityComponent(opacity: min(1, t * 4)))
            if t >= 1 {
                p.landedAt = p.elapsed
                card.transform = resting
                card.components.remove(OpacityComponent.self)
                Haptics.place()
            }
        } else if let landed = p.landedAt {
            // A small settle once it lands.
            let u = (p.elapsed - landed) / 0.28
            if u < 1 {
                var settled = resting
                settled.scale = resting.scale * (1 + 0.045 * sin(u * .pi))
                card.transform = settled
            } else {
                card.transform = resting
                if !p.autoClose {
                    placement = nil
                    isPlacing = false
                    return
                }
                if p.elapsed - landed > Self.placementHold {
                    completePlacement(keepOpen: false)
                    return
                }
            }
        }
        placement = p
    }

    /// Start of the flight in camera space: centred just in front of the lens, facing it, about the
    /// size the photo had on screen in the review bubble.
    private func flightStartTransform(endingAt resting: Transform, in parent: Entity) -> Transform {
        let end = Transform(matrix: parent.transformMatrix(relativeTo: nil) * resting.matrix)
        var start = Transform()
        start.translation = [0, 0.03, -0.7]
        let largest = max(end.scale.x, end.scale.y, 0.001)
        start.scale = end.scale * (0.3 / largest)
        start.scale.z = end.scale.z
        return start
    }

    private static func easeInOut(_ t: Float) -> Float {
        // Quintic smootherstep: soft departure and a gentle arrival.
        let c = min(max(t, 0), 1)
        return c * c * c * (c * (c * 6 - 15) + 10)
    }
}
