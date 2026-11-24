import SwiftData
import SwiftUI

/// Native search over the saved collection. Suggestions (from the pieces themselves) appear while
/// typing; the Search key or the "Search for…" row runs the search and lists matching pieces, each
/// of which can be opened or shown in its compartment of the 3D wardrobe.
struct SearchView: View {
    /// Called with a piece to reveal in the wardrobe (the sheet dismisses first).
    let onLocate: (ClothingItem) -> Void

    @Environment(\.dismiss) private var dismiss
    @Query(sort: \ClothingItem.createdAt, order: .reverse) private var items: [ClothingItem]
    @State private var query = ""
    @State private var submitted: String?
    @State private var isSearchPresented = true
    @FocusState private var isFieldFocused: Bool
    @State private var selectedItem: ClothingItem?

    private var results: [ClothingItem] {
        guard let submitted else { return [] }
        return ClothingSearch.results(for: submitted, in: items)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if let submitted {
                        resultsSection(for: submitted)
                    } else {
                        browseSection
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 30)
                .animation(.smooth(duration: 0.3), value: submitted)
            }
            .scrollDismissesKeyboard(.immediately)
            .background(Palette.backdrop.ignoresSafeArea())
            .navigationTitle("Search")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done", systemImage: "xmark") { dismiss() }
                        .tint(Palette.walnut)
                }
            }
            .searchable(text: $query, isPresented: $isSearchPresented,
                        placement: .navigationBarDrawer(displayMode: .always),
                        prompt: "Name, colour, category…")
            .searchFocused($isFieldFocused)
            .searchSuggestions { suggestionRows }
            .onSubmit(of: .search) { run() }
            .onChange(of: query) { _, value in
                // Editing the text returns to suggestions; clearing it resets the results.
                if value.trimmingCharacters(in: .whitespaces).isEmpty { submitted = nil }
            }
            .sheet(item: $selectedItem) { item in
                ItemDetailView(item: item)
                    .presentationDetents([.large])
            }
        }
        .tint(Palette.walnut)
        .task { isFieldFocused = true }
    }

    private func run(_ text: String? = nil) {
        let value = (text ?? query).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return }
        if let text { query = text }
        submitted = value
        isFieldFocused = false
        Haptics.select()
    }

    // MARK: Suggestions (while typing)

    @ViewBuilder
    private var suggestionRows: some View {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        if !trimmed.isEmpty, isFieldFocused {
            Button { run() } label: {
                Label("Search for “\(trimmed)”", systemImage: "magnifyingglass")
                    .foregroundStyle(Palette.walnut)
            }
            ForEach(ClothingSearch.suggestions(for: trimmed, in: items), id: \.self) { phrase in
                Button { run(phrase) } label: {
                    Label(phrase, systemImage: "arrow.up.left")
                        .foregroundStyle(Palette.textPrimary)
                }
            }
            let matches = ClothingSearch.results(for: trimmed, in: items).prefix(4)
            if !matches.isEmpty {
                Section("Pieces") {
                    ForEach(Array(matches)) { item in
                        Button { run(item.displayName) } label: {
                            SearchResultLabel(item: item, compact: true)
                        }
                    }
                }
            }
        }
    }

    // MARK: Results

    @ViewBuilder
    private func resultsSection(for text: String) -> some View {
        let found = results
        if found.isEmpty {
            ContentUnavailableView {
                Label("No pieces found", systemImage: "magnifyingglass")
            } description: {
                Text("Nothing in your wardrobe matches “\(text)”. Try a colour, a category or where it's kept.")
            }
            .foregroundStyle(Palette.walnut)
            .padding(.top, 40)
        } else {
            Text(found.count == 1 ? "1 piece" : "\(found.count) pieces")
                .eyebrowStyle()
                .padding(.leading, 4)
            LazyVStack(spacing: 10) {
                ForEach(found) { item in
                    SearchResultRow(item: item,
                                    onOpen: { selectedItem = item },
                                    onLocate: { locate(item) })
                }
            }
        }
    }

    // MARK: Browse (empty query)

    @ViewBuilder
    private var browseSection: some View {
        if items.isEmpty {
            ContentUnavailableView {
                Label("Your wardrobe is empty", systemImage: "hanger")
            } description: {
                Text("Pieces you add with the + button can be found here by name, colour or category.")
            }
            .foregroundStyle(Palette.walnut)
            .padding(.top, 40)
        } else {
            Text("Search by").eyebrowStyle().padding(.leading, 4)
            FlowChips(terms: browseTerms) { run($0) }
            Text("Recently added").eyebrowStyle().padding(.leading, 4).padding(.top, 6)
            LazyVStack(spacing: 10) {
                ForEach(items.prefix(6)) { item in
                    SearchResultRow(item: item, onOpen: { selectedItem = item }, onLocate: { locate(item) })
                }
            }
        }
    }

    /// Categories and colours that actually occur in the collection.
    private var browseTerms: [String] {
        let categories = ClothingCategory.allCases.filter { c in items.contains { $0.category == c } }.map(\.title)
        var seen = Set<ColorFamily>()
        let colors = items.map(\.colorFamily).filter { seen.insert($0).inserted }.prefix(6).map(\.title)
        return categories + colors
    }

    private func locate(_ item: ClothingItem) {
        dismiss()
        onLocate(item)
    }
}

/// Image, name, colour and location of one piece.
private struct SearchResultLabel: View {
    let item: ClothingItem
    var compact = false

    var body: some View {
        HStack(spacing: 12) {
            ItemThumbnail(item: item, cornerRadius: compact ? 8 : 12, showsColor: false)
                .frame(width: compact ? 36 : 58, height: compact ? 36 : 58)
            VStack(alignment: .leading, spacing: 3) {
                Text(item.displayName)
                    .font(.system(size: compact ? 15 : 16, weight: .medium))
                    .foregroundStyle(Palette.textPrimary)
                    .lineLimit(1)
                HStack(spacing: 6) {
                    Circle().fill(Color(hex: item.colorHex)).frame(width: 9, height: 9)
                        .overlay(Circle().strokeBorder(Palette.hairline, lineWidth: 0.5))
                    Text("\(item.colorFamily.title) · \(item.category.singularTitle)")
                        .font(Typography.caption)
                        .foregroundStyle(Palette.textSecondary)
                }
                if !compact, let spec = WardrobeLayout.compartment(item.compartmentID) {
                    Label("\(spec.title) · \(spec.wall.title)", systemImage: spec.isDrawer ? "archivebox" : "cabinet")
                        .font(Typography.caption)
                        .foregroundStyle(Palette.textSecondary)
                        .labelStyle(.titleAndIcon)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct SearchResultRow: View {
    let item: ClothingItem
    let onOpen: () -> Void
    let onLocate: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Button(action: onOpen) {
                SearchResultLabel(item: item)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Shows the details of this piece")

            Button(action: onLocate) {
                Image(systemName: "location.viewfinder")
                    .font(.system(size: 17, weight: .regular))
                    .foregroundStyle(Palette.walnut)
                    .frame(width: 44, height: 44)
                    .contentShape(.circle)
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.interactive(), in: .circle)
            .accessibilityLabel("Show in wardrobe")
        }
        .padding(10)
        .background(CardBackground(cornerRadius: 18))
    }
}

/// Wrapping row of tappable term chips.
private struct FlowChips: View {
    let terms: [String]
    let onSelect: (String) -> Void

    var body: some View {
        FlowLayout(spacing: 8) {
            ForEach(terms, id: \.self) { term in
                Button { onSelect(term) } label: {
                    Text(term)
                        .font(Typography.label)
                        .foregroundStyle(Palette.walnut)
                        .padding(.horizontal, 12)
                        .frame(height: 32)
                        .background(Capsule().fill(Palette.ivory.opacity(0.7)))
                        .overlay(Capsule().strokeBorder(Palette.hairline, lineWidth: 0.5))
                }
                .buttonStyle(.plain)
            }
        }
    }
}

/// Minimal left-aligned wrapping layout.
private struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, maxX: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width { x = 0; y += rowHeight + spacing; rowHeight = 0 }
            x += size.width + spacing
            maxX = max(maxX, x - spacing)
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: min(maxX, width), height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > bounds.minX, x + size.width > bounds.maxX { x = bounds.minX; y += rowHeight + spacing; rowHeight = 0 }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}
