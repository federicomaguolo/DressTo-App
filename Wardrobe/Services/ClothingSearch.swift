import Foundation

/// Text search over the saved collection: names, descriptions, detected labels, colours,
/// categories and the compartment each piece is kept in.
@MainActor
enum ClothingSearch {
    /// Lower-cased, accent-free form used for matching.
    nonisolated static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: .current)
    }

    private nonisolated static func words(_ text: String) -> [String] {
        fold(text).split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }

    /// Searchable fields of a piece, strongest first (weight, text).
    private static func fields(of item: ClothingItem) -> [(Int, String)] {
        var fields: [(Int, String)] = []
        if let name = item.name, !name.isEmpty { fields.append((6, name)) }
        if let label = item.label, !label.isEmpty { fields.append((4, label)) }
        fields.append((3, item.colorFamily.title))
        if let secondary = item.secondaryColorFamily { fields.append((2, secondary.title)) }
        fields.append((3, "\(item.category.title) \(item.category.singularTitle)"))
        if let notes = item.notes, !notes.isEmpty { fields.append((2, notes)) }
        if let spec = WardrobeLayout.compartment(item.compartmentID) {
            fields.append((1, "\(spec.title) \(spec.wall.title)"))
        }
        return fields
    }

    /// Pieces where every query word starts a word of some field, best matches first.
    static func results(for query: String, in items: [ClothingItem]) -> [ClothingItem] {
        let terms = words(query)
        guard !terms.isEmpty else { return [] }
        var scored: [(ClothingItem, Int)] = []
        for item in items {
            let indexed = fields(of: item).map { ($0.0, words($0.1)) }
            var score = 0
            var matchedAll = true
            for term in terms {
                var best = 0
                for (weight, fieldWords) in indexed {
                    if fieldWords.contains(term) { best = max(best, weight * 2) }
                    else if fieldWords.contains(where: { $0.hasPrefix(term) }) { best = max(best, weight) }
                }
                if best == 0 { matchedAll = false; break }
                score += best
            }
            if matchedAll { scored.append((item, score)) }
        }
        return scored
            .sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0.createdAt > $1.0.createdAt }
            .map(\.0)
    }

    /// Completions drawn from the collection itself (names, labels, "Navy Tops", compartments…)
    /// that continue what the user is typing.
    static func suggestions(for query: String, in items: [ClothingItem], limit: Int = 5) -> [String] {
        let folded = fold(query).trimmingCharacters(in: .whitespaces)
        guard !folded.isEmpty else { return [] }
        var counts: [String: Int] = [:]
        for item in items {
            var phrases: [String] = []
            if let name = item.name, !name.isEmpty { phrases.append(name) }
            if let label = item.label, !label.isEmpty { phrases.append(label) }
            phrases.append("\(item.colorFamily.title) \(item.category.title.lowercased())")
            phrases.append(item.category.title)
            phrases.append(item.colorFamily.title)
            if let spec = WardrobeLayout.compartment(item.compartmentID) { phrases.append(spec.title) }
            for phrase in Set(phrases) { counts[phrase, default: 0] += 1 }
        }
        let terms = words(query)
        let matches = counts.keys.filter { phrase in
            let phraseWords = words(phrase)
            let foldedPhrase = fold(phrase)
            if foldedPhrase == folded { return false }
            return foldedPhrase.hasPrefix(folded)
                || terms.allSatisfy { term in phraseWords.contains { $0.hasPrefix(term) } }
        }
        return matches
            .sorted { a, b in
                let pa = fold(a).hasPrefix(folded), pb = fold(b).hasPrefix(folded)
                if pa != pb { return pa }
                if counts[a]! != counts[b]! { return counts[a]! > counts[b]! }
                return a.count < b.count
            }
            .prefix(limit)
            .map { $0 }
    }
}
