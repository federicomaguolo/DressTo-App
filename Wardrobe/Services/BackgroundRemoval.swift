import CoreGraphics
import Foundation
import simd

/// Classical subject extraction for product-style photos (a garment laid flat or hung against a
/// plain backdrop). Used when Vision's foreground segmentation is unavailable or finds nothing.
///
/// 1. Model the backdrop from the image border (median CIELAB colour + spread).
/// 2. Classify pixels by a shadow-tolerant colour distance (lightness down-weighted).
/// 3. Keep the largest connected region, fill its holes, feather the edge.
/// 4. Upsample the mask and apply it as alpha at full resolution.
nonisolated enum BackgroundRemoval {
    private static let side = 256

    static func cutout(from image: CGImage) -> CGImage? {
        let n = side
        var pixels = [UInt8](repeating: 0, count: n * n * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let ctx = CGContext(data: buffer.baseAddress, width: n, height: n, bitsPerComponent: 8,
                                      bytesPerRow: n * 4, space: ImageProcessing.sRGB,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.interpolationQuality = .medium
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: n, height: n))
            return true
        }
        guard drawn else { return nil }

        var lab = [SIMD3<Float>](repeating: .zero, count: n * n)
        for i in 0..<(n * n) {
            let rgb = SIMD3<Float>(Float(pixels[i * 4]), Float(pixels[i * 4 + 1]), Float(pixels[i * 4 + 2])) / 255
            lab[i] = ColorAnalyzer.srgbToLab(rgb)
        }

        // Backdrop model from a border ring.
        let ring = 8
        var border: [SIMD3<Float>] = []
        border.reserveCapacity(n * ring * 4)
        for y in 0..<n {
            for x in 0..<n where x < ring || y < ring || x >= n - ring || y >= n - ring {
                border.append(lab[y * n + x])
            }
        }
        func median(_ k: Int) -> Float {
            let sorted = border.map { $0[k] }.sorted()
            return sorted[sorted.count / 2]
        }
        let background = SIMD3<Float>(median(0), median(1), median(2))
        func distance(_ c: SIMD3<Float>) -> Float {
            let d = c - background
            return sqrt(0.45 * 0.45 * d.x * d.x + d.y * d.y + d.z * d.z)   // shadows mostly change lightness
        }
        let spreads = border.map(distance).sorted()
        let spread = spreads[spreads.count * 3 / 4]
        // A busy or patterned backdrop can't be modelled reliably.
        guard spread < 14 else { return nil }
        let threshold = max(9, spread * 2.4)

        var mask = [Bool](repeating: false, count: n * n)
        for i in 0..<(n * n) { mask[i] = distance(lab[i]) > threshold }

        // 4-connected foreground components. The garment is the largest one plus any other
        // substantial region that doesn't touch the frame (handles, straps, the second shoe…).
        var label = [Int32](repeating: 0, count: n * n)
        var sizes: [Int] = [0]
        var touchesBorder: [Bool] = [false]
        var queue: [Int] = []
        queue.reserveCapacity(n * n)
        for start in 0..<(n * n) where mask[start] && label[start] == 0 {
            let current = Int32(sizes.count)
            label[start] = current
            queue.removeAll(keepingCapacity: true)
            queue.append(start)
            var head = 0
            var border = false
            while head < queue.count {
                let p = queue[head]; head += 1
                let x = p % n, y = p / n
                if x == 0 || y == 0 || x == n - 1 || y == n - 1 { border = true }
                for (dx, dy) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
                    let nx = x + dx, ny = y + dy
                    guard nx >= 0, ny >= 0, nx < n, ny < n else { continue }
                    let q = ny * n + nx
                    if mask[q] && label[q] == 0 { label[q] = current; queue.append(q) }
                }
            }
            sizes.append(queue.count)
            touchesBorder.append(border)
        }
        guard let bestSize = sizes.dropFirst().max(), bestSize > 0 else { return nil }
        var keep = [Bool](repeating: false, count: sizes.count)
        for l in 1..<sizes.count {
            keep[l] = sizes[l] == bestSize || (sizes[l] >= bestSize * 6 / 100 && !touchesBorder[l])
        }
        let keptPixels = (1..<sizes.count).filter { keep[$0] }.reduce(0) { $0 + sizes[$1] }
        let coverage = Double(keptPixels) / Double(n * n)
        guard coverage > 0.03, coverage < 0.88 else { return nil }
        func isSubject(_ p: Int) -> Bool { label[p] > 0 && keep[Int(label[p])] }

        // Background reachable from the border without crossing the subject.
        var outside = [Bool](repeating: false, count: n * n)
        queue.removeAll(keepingCapacity: true)
        for i in 0..<n {
            for p in [i, (n - 1) * n + i, i * n, i * n + n - 1] where !isSubject(p) && !outside[p] {
                outside[p] = true
                queue.append(p)
            }
        }
        var head = 0
        while head < queue.count {
            let p = queue[head]; head += 1
            let x = p % n, y = p / n
            for (dx, dy) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
                let nx = x + dx, ny = y + dy
                guard nx >= 0, ny >= 0, nx < n, ny < n else { continue }
                let q = ny * n + nx
                if !outside[q] && !isSubject(q) { outside[q] = true; queue.append(q) }
            }
        }

        // Enclosed background regions: large ones are see-through (inside a bag handle), small
        // ones are noise inside the garment and get filled.
        var holeLabel = [Int32](repeating: 0, count: n * n)
        var filled = [Bool](repeating: false, count: n * n)
        var holeCount: Int32 = 0
        let maxFilledHole = n * n * 12 / 1000
        for start in 0..<(n * n) where !outside[start] && !isSubject(start) && holeLabel[start] == 0 {
            holeCount += 1
            holeLabel[start] = holeCount
            queue.removeAll(keepingCapacity: true)
            queue.append(start)
            var head = 0
            while head < queue.count {
                let p = queue[head]; head += 1
                let x = p % n, y = p / n
                for (dx, dy) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
                    let nx = x + dx, ny = y + dy
                    guard nx >= 0, ny >= 0, nx < n, ny < n else { continue }
                    let q = ny * n + nx
                    if !outside[q] && !isSubject(q) && holeLabel[q] == 0 { holeLabel[q] = holeCount; queue.append(q) }
                }
            }
            if queue.count <= maxFilledHole { for p in queue { filled[p] = true } }
        }

        // Feathered alpha (two box-blur passes) as an 8-bit grey mask.
        var alpha = [Float](repeating: 0, count: n * n)
        for i in 0..<(n * n) { alpha[i] = (isSubject(i) || filled[i]) ? 1 : 0 }
        for _ in 0..<2 { alpha = boxBlur(alpha, n: n) }
        var grey = [UInt8](repeating: 0, count: n * n)
        for i in 0..<(n * n) {
            // Steepen so the interior stays fully opaque and only the rim is soft.
            let a = min(max((alpha[i] - 0.25) / 0.5, 0), 1)
            grey[i] = UInt8(a * 255)
        }
        guard let provider = CGDataProvider(data: Data(grey) as CFData),
              let maskImage = CGImage(width: n, height: n, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: n,
                                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: 0),
                                      provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent),
              let ctx = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: ImageProcessing.sRGB, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            return nil
        }
        let rect = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        ctx.interpolationQuality = .high
        ctx.clip(to: rect, mask: maskImage)
        ctx.draw(image, in: rect)
        return ctx.makeImage()
    }

    private static func boxBlur(_ values: [Float], n: Int) -> [Float] {
        var horizontal = values
        for y in 0..<n {
            for x in 0..<n {
                var sum: Float = 0, count: Float = 0
                for dx in -1...1 {
                    let nx = x + dx
                    if nx >= 0 && nx < n { sum += values[y * n + nx]; count += 1 }
                }
                horizontal[y * n + x] = sum / count
            }
        }
        var result = horizontal
        for y in 0..<n {
            for x in 0..<n {
                var sum: Float = 0, count: Float = 0
                for dy in -1...1 {
                    let ny = y + dy
                    if ny >= 0 && ny < n { sum += horizontal[ny * n + x]; count += 1 }
                }
                result[y * n + x] = sum / count
            }
        }
        return result
    }
}
