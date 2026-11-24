import Foundation
import Observation
import SwiftUI

/// Pushed destinations.
enum AppRoute: Hashable {
    case savedItems
    case outfit(UUID)
}

/// Top-level navigation and shared scene state.
@MainActor
@Observable
final class AppModel {
    enum Page: Hashable { case wardrobe, studio }

    /// Which of the two stacked 3D environments is shown (the studio lives below the wardrobe).
    var page: Page = .wardrobe
    /// Navigation path for pushed screens (Saved Items, outfit details).
    var path = NavigationPath()
    /// The camera capture flow, when presented.
    var capture: CaptureRequest?

    let wardrobe = WardrobeSceneController()
    let studio = OutfitStudioController()

    /// Outfit being composed in the studio (kept across launches).
    var draft: [OutfitSlot: UUID] = AppModel.loadDraft() {
        didSet { AppModel.storeDraft(draft) }
    }

    private static let draftKey = "studio.draft"

    private static func loadDraft() -> [OutfitSlot: UUID] {
        guard let stored = UserDefaults.standard.dictionary(forKey: draftKey) as? [String: String] else { return [:] }
        var result: [OutfitSlot: UUID] = [:]
        for (slot, id) in stored {
            if let slot = OutfitSlot(rawValue: slot), let uuid = UUID(uuidString: id) { result[slot] = uuid }
        }
        return result
    }

    private static func storeDraft(_ draft: [OutfitSlot: UUID]) {
        let stored = Dictionary(uniqueKeysWithValues: draft.map { ($0.key.rawValue, $0.value.uuidString) })
        UserDefaults.standard.set(stored, forKey: draftKey)
    }

    /// Vertical paging is suspended while a compartment or picker is open.
    var isPagingLocked: Bool { wardrobe.focusedCompartmentID != nil || studio.highlightedSlot != nil }

    /// Live vertical drag offset between the two environments (points, negative = toward the studio).
    var pageDragOffset: CGFloat = 0
    /// Full travel distance between the pages, reported by the pager.
    var pageTravel: CGFloat = 874

    /// Fed by each screen's own drag gesture when the drag is vertical.
    func pageDragChanged(_ translation: CGFloat) {
        guard !isPagingLocked else { return }
        if page == .wardrobe {
            pageDragOffset = translation < 0 ? translation : translation * 0.12
        } else {
            pageDragOffset = translation > 0 ? translation : translation * 0.12
        }
    }

    func pageDragEnded(translation: CGFloat, predicted: CGFloat) {
        guard !isPagingLocked else {
            pageDragOffset = 0
            return
        }
        let threshold = pageTravel * 0.2
        var target = page
        if page == .wardrobe, translation < -threshold || predicted < -pageTravel * 0.45 { target = .studio }
        if page == .studio, translation > threshold || predicted > pageTravel * 0.45 { target = .wardrobe }
        if target != page { Haptics.step() }
        withAnimation(Motion.page) {
            page = target
            pageDragOffset = 0
        }
    }

    func startCapture(compartmentID: String?) {
        capture = CaptureRequest(compartmentID: compartmentID)
    }

    /// A piece was just saved from the capture flow: once the camera cover has slid away, show it
    /// travelling into the compartment it was stored in.
    func didAdd(_ item: ClothingItem) {
        guard page == .wardrobe else { return }
        let visual = item.visual
        let compartmentID = item.compartmentID
        // Decode the texture while the cover dismisses so the flight starts without a hitch.
        Task { _ = await ItemTextureCache.shared.texture(for: visual) }
        Task {
            try? await Task.sleep(for: .milliseconds(450))
            await wardrobe.playPlacement(of: visual, in: compartmentID)
        }
    }

    func showStudio() {
        if wardrobe.focusedCompartmentID != nil { wardrobe.closeFocused() }
        guard page != .studio else { return }
        Haptics.step()
        withAnimation(Motion.page) { page = .studio }
    }

    func showWardrobe() {
        guard page != .wardrobe else { return }
        Haptics.step()
        withAnimation(Motion.page) { page = .wardrobe }
    }
}

/// Parameters of one camera capture session.
struct CaptureRequest: Identifiable, Hashable {
    let id = UUID()
    /// Destination compartment; nil when launched from the main screen (category chosen by the user).
    let compartmentID: String?
}
