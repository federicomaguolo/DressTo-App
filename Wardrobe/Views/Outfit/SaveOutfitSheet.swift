import SwiftUI
import UIKit

/// Names and saves the composed outfit; the date is attached automatically.
struct SaveOutfitSheet: View {
    let pieces: [OutfitSlot: UIImage]
    var onSave: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @FocusState private var nameFocused: Bool
    private let date = Date.now

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    OutfitCollage(pieces: pieces, showsPlaceholders: true)
                        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                        .padding(8)
                        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 32, style: .continuous))
                        .frame(maxWidth: 260)

                    VStack(alignment: .leading, spacing: 8) {
                        Text("Name").eyebrowStyle()
                        TextField("Outfit name", text: $name)
                            .font(.system(size: 20, weight: .regular))
                            .foregroundStyle(Palette.walnut)
                            .focused($nameFocused)
                            .submitLabel(.done)
                            .onSubmit(save)
                            .padding(.horizontal, 16)
                            .frame(height: 52)
                            .background(CardBackground(cornerRadius: 14))
                        HStack(spacing: 6) {
                            Image(systemName: "calendar")
                            Text(date.formatted(date: .long, time: .omitted))
                        }
                        .font(Typography.label)
                        .foregroundStyle(Palette.textSecondary)
                        .padding(.top, 2)
                    }
                }
                .padding(20)
            }
            .background(LinearGradient(colors: [Palette.ivory, Palette.beige], startPoint: .top, endPoint: .bottom).ignoresSafeArea())
            .navigationTitle("Save Outfit")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .fontWeight(.semibold)
                }
            }
            .onAppear {
                name = "Look · \(date.formatted(.dateTime.day().month(.abbreviated)))"
                nameFocused = true
            }
        }
    }

    private func save() {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        onSave(trimmed.isEmpty ? "Untitled look" : trimmed)
        dismiss()
    }
}
