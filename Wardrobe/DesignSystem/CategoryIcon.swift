import SwiftUI

/// Line icon for a clothing category or outfit slot. Uses SF Symbols where Apple provides a glyph
/// and a hand-drawn path (matching SF Symbols' stroke weight) for trousers, which has none.
struct CategoryIcon: View {
    enum Glyph: Hashable {
        case symbol(String)
        case trousers
    }

    let glyph: Glyph
    var size: CGFloat = 22
    var weight: Font.Weight = .light

    var body: some View {
        switch glyph {
        case .symbol(let name):
            Image(systemName: name)
                .font(.system(size: size, weight: weight))
        case .trousers:
            TrousersShape()
                .stroke(style: StrokeStyle(lineWidth: max(1, size * strokeFactor), lineCap: .round, lineJoin: .round))
                .frame(width: size * 0.92, height: size * 1.04)
        }
    }

    private var strokeFactor: CGFloat {
        switch weight {
        case .ultraLight, .thin: return 0.045
        case .light: return 0.06
        case .regular: return 0.075
        default: return 0.09
        }
    }
}

/// Minimal trousers outline drawn in a unit rect.
struct TrousersShape: Shape {
    func path(in rect: CGRect) -> Path {
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + x * rect.width, y: rect.minY + y * rect.height)
        }
        var path = Path()
        // Outline
        path.move(to: p(0.20, 0.04))
        path.addLine(to: p(0.80, 0.04))
        path.addLine(to: p(0.90, 0.96))
        path.addLine(to: p(0.60, 0.96))
        path.addLine(to: p(0.50, 0.38))
        path.addLine(to: p(0.40, 0.96))
        path.addLine(to: p(0.10, 0.96))
        path.closeSubpath()
        // Waistband
        path.move(to: p(0.19, 0.15))
        path.addLine(to: p(0.81, 0.15))
        // Fly
        path.move(to: p(0.50, 0.15))
        path.addLine(to: p(0.50, 0.30))
        return path
    }
}
