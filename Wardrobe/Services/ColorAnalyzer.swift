import CoreGraphics
import Foundation
import simd

/// Result of dominant-colour analysis for one garment.
nonisolated struct ColorAnalysis: Sendable, Equatable {
    var dominantRGB: SIMD3<Float>
    var family: ColorFamily
    var secondaryFamily: ColorFamily?

    var hex: String {
        let r = Int((dominantRGB.x * 255).rounded()), g = Int((dominantRGB.y * 255).rounded()), b = Int((dominantRGB.z * 255).rounded())
        return String(format: "#%02X%02X%02X", min(max(r, 0), 255), min(max(g, 0), 255), min(max(b, 0), 255))
    }
}

/// Finds the colour of the garment itself, robustly to the conditions of a real photo.
///
/// 1. **Isolate the garment.** With a foreground mask (Vision subject segmentation, or the classical
///    backdrop model) only garment pixels are sampled; the mask is eroded so edge pixels blended
///    with the background are ignored. Skin (a wearer's arms, neck, a hand) is down-weighted unless
///    the garment itself is skin-toned.
/// 2. **Normalise the light.** A shades-of-grey estimate of the illuminant over the whole frame
///    removes most of a warm/cool cast, and under-exposed photos are brightened (bounded), so a white
///    shirt in a dim room is still white.
/// 3. **Ignore shading.** Pixels are clustered in CIELAB with lightness down-weighted, and clusters
///    that differ only by shading (folds, shadows, sheen) are merged, so the dominant colour is the
///    garment's — not its darkest fold or its highlight.
/// 4. **Name it** against reference swatches (CIEDE2000), with very low-chroma colours restricted to
///    the neutrals. A second distinct colour covering a large share is kept as a secondary colour
///    (stripes, checks, colour blocks).
nonisolated enum ColorAnalyzer {
    private static let sampleSide = 128

    /// Tunables (measured on the synthetic garment set; see the project notes).
    struct Tuning {
        var whiteBalanceStrength: Float = 0.35
        var exposureTarget: Float = 0.82
        var maxExposureGain: Float = 2.6
        var lightnessWeight: Float = 0.5
        var mergeChromaDistance: Float = 11
        var skinWeight: Float = 0.12
        var neutralChroma: Float = 6
        var erode = true
        var merge = true
    }
    nonisolated(unsafe) static var tuning = Tuning()

    static func analyze(image: CGImage, cutout: CGImage?) -> ColorAnalysis {
        guard let photo = rgbaPixels(image) else {
            return ColorAnalysis(dominantRGB: [0.5, 0.5, 0.5], family: .grey, secondaryFamily: nil)
        }
        let correction = lightCorrection(photo)
        let maskAlpha: [Float]? = cutout.flatMap(rgbaPixels).map { pixels in
            stride(from: 3, to: pixels.count, by: 4).map { Float(pixels[$0]) / 255 }
        }
        var samples = maskAlpha.map { garmentSamples(photo, alpha: $0, correction: correction) }
            ?? backgroundRejectedSamples(photo, correction: correction)
        if samples.count < 12 { samples = centreSamples(photo, correction: correction) }
        downweightSkin(&samples)

        let clusters = mergedClusters(samples)
        guard let dominant = clusters.first else {
            return ColorAnalysis(dominantRGB: [0.5, 0.5, 0.5], family: .grey, secondaryFamily: nil)
        }
        let dominantFamily = family(forLab: dominant.center)
        var secondary: ColorFamily?
        let total = clusters.reduce(0) { $0 + $1.weight }
        for cluster in clusters.dropFirst() where cluster.weight / total > 0.22 {
            let f = family(forLab: cluster.center)
            if f != dominantFamily && deltaE2000(cluster.center, dominant.center) > 18 {
                secondary = f
                break
            }
        }
        return ColorAnalysis(dominantRGB: labToSRGB(dominant.center), family: dominantFamily, secondaryFamily: secondary)
    }

    // MARK: Pixels

    private struct Sample { var lab: SIMD3<Float>; var weight: Float }

    private static func rgbaPixels(_ image: CGImage) -> [UInt8]? {
        let side = sampleSide
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let ok = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let ctx = CGContext(data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8,
                                      bytesPerRow: side * 4, space: ImageProcessing.sRGB,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.interpolationQuality = .medium
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        return ok ? pixels : nil
    }

    private static func linear(_ v: Float) -> Float { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
    private static func gamma(_ v: Float) -> Float { v <= 0.0031308 ? 12.92 * v : 1.055 * pow(max(v, 0), 1 / 2.4) - 0.055 }

    // MARK: Light normalisation

    /// Per-channel gains in linear light: partial white balance (shades of grey, p = 6) times a
    /// bounded exposure gain.
    private static func lightCorrection(_ pixels: [UInt8]) -> SIMD3<Float> {
        let t = tuning
        var sum = SIMD3<Float>.zero
        var luminances: [Float] = []
        luminances.reserveCapacity(pixels.count / 4)
        for i in stride(from: 0, to: pixels.count, by: 4) {
            let c = SIMD3(linear(Float(pixels[i]) / 255), linear(Float(pixels[i + 1]) / 255), linear(Float(pixels[i + 2]) / 255))
            luminances.append(0.2126 * c.x + 0.7152 * c.y + 0.0722 * c.z)
            // Clipped pixels carry no information about the illuminant.
            if max(c.x, c.y, c.z) < 0.98 {
                let c2 = c * c, c6 = c2 * c2 * c2
                sum += c6
            }
        }
        var gains = SIMD3<Float>(repeating: 1)
        if sum.x > 0, sum.y > 0, sum.z > 0 {
            let illuminant = SIMD3(pow(sum.x, 1 / 6), pow(sum.y, 1 / 6), pow(sum.z, 1 / 6))
            let grey = (illuminant.x + illuminant.y + illuminant.z) / 3
            let full = SIMD3<Float>(repeating: grey) / illuminant
            gains = SIMD3<Float>(repeating: 1) + (full - 1) * t.whiteBalanceStrength
            // Keep luminance unchanged by the white balance itself.
            let lum = 0.2126 * gains.x + 0.7152 * gains.y + 0.0722 * gains.z
            gains /= lum
        }
        luminances.sort()
        let bright = luminances[min(luminances.count - 1, luminances.count * 98 / 100)]
        let targetLinear = linear(t.exposureTarget)
        if bright > 0.001, bright < targetLinear {
            gains *= min(targetLinear / bright, t.maxExposureGain)
        }
        return gains
    }

    private static func correctedLab(_ pixels: [UInt8], _ i: Int, _ gains: SIMD3<Float>, unpremultiply: Float = 1) -> SIMD3<Float> {
        var c = SIMD3(Float(pixels[i]), Float(pixels[i + 1]), Float(pixels[i + 2])) / 255 / unpremultiply
        c = simd_clamp(c, .zero, .one)
        let lin = SIMD3(linear(c.x), linear(c.y), linear(c.z)) * gains
        let srgb = simd_clamp(SIMD3(gamma(lin.x), gamma(lin.y), gamma(lin.z)), .zero, .one)
        return srgbToLab(srgb)
    }

    // MARK: Sampling

    /// Garment pixels under the mask, away from its edge.
    private static func garmentSamples(_ photo: [UInt8], alpha: [Float], correction: SIMD3<Float>) -> [Sample] {
        let side = sampleSide
        var samples: [Sample] = []
        for y in 0..<side {
            for x in 0..<side {
                let a = alpha[y * side + x]
                guard a > 0.6 else { continue }
                if tuning.erode {
                    // Erode by two pixels: edge pixels mix garment and background.
                    var interior = true
                    outer: for dy in -2...2 {
                        for dx in -2...2 where abs(dx) + abs(dy) <= 2 {
                            let nx = x + dx, ny = y + dy
                            if nx < 0 || ny < 0 || nx >= side || ny >= side || alpha[ny * side + nx] < 0.5 { interior = false; break outer }
                        }
                    }
                    if !interior { continue }
                }
                samples.append(Sample(lab: correctedLab(photo, (y * side + x) * 4, correction), weight: 1))
            }
        }
        // Very thin garments (straps, laces) may vanish when eroded.
        if samples.count < 30 {
            samples = []
            for i in 0..<(side * side) where alpha[i] > 0.6 {
                samples.append(Sample(lab: correctedLab(photo, i * 4, correction), weight: alpha[i]))
            }
        }
        return samples
    }

    /// Without a mask: reject pixels that look like the (border-estimated) background.
    private static func backgroundRejectedSamples(_ photo: [UInt8], correction: SIMD3<Float>) -> [Sample] {
        let side = sampleSide
        func lab(_ x: Int, _ y: Int) -> SIMD3<Float> { correctedLab(photo, (y * side + x) * 4, correction) }
        let ring = max(3, side / 16)
        var border: [SIMD3<Float>] = []
        for y in 0..<side {
            for x in 0..<side where x < ring || y < ring || x >= side - ring || y >= side - ring {
                border.append(lab(x, y))
            }
        }
        let background = median(border)
        let spread = border.map { deltaE76($0, background) }.sorted()[border.count * 3 / 4]
        let threshold = max(9, min(spread * 1.6, 26))
        var samples: [Sample] = []
        let center = Float(side - 1) / 2
        for y in 0..<side {
            for x in 0..<side {
                let c = lab(x, y)
                let foreground = smoothstep(threshold * 0.7, threshold * 1.3, deltaE76(c, background))
                let dx = (Float(x) - center) / Float(side), dy = (Float(y) - center) / Float(side)
                let w = foreground * exp(-(dx * dx + dy * dy) / (2 * 0.3 * 0.3))
                if w > 0.15 { samples.append(Sample(lab: c, weight: w)) }
            }
        }
        return samples.count >= 40 ? samples : centreSamples(photo, correction: correction)
    }

    private static func centreSamples(_ photo: [UInt8], correction: SIMD3<Float>) -> [Sample] {
        let side = sampleSide
        var samples: [Sample] = []
        for y in side / 4..<side * 3 / 4 {
            for x in side / 4..<side * 3 / 4 {
                samples.append(Sample(lab: correctedLab(photo, (y * side + x) * 4, correction), weight: 1))
            }
        }
        return samples
    }

    /// Typical skin in CIELAB: moderately light, warm hue, moderate chroma.
    private static func isSkinLike(_ lab: SIMD3<Float>) -> Bool {
        let chroma = sqrt(lab.y * lab.y + lab.z * lab.z)
        let hue = atan2(lab.z, lab.y) * 180 / .pi
        return lab.x > 25 && lab.x < 88 && chroma > 9 && chroma < 45 && hue > 25 && hue < 72 && lab.y > 5
    }

    /// Skin from a wearer or a hand shouldn't vote, unless most of the "garment" is skin-toned
    /// (then it's the garment's own colour: beige, camel, nude).
    private static func downweightSkin(_ samples: inout [Sample]) {
        let skin = samples.indices.filter { isSkinLike(samples[$0].lab) }
        guard !skin.isEmpty, Float(skin.count) / Float(samples.count) < 0.4 else { return }
        for i in skin { samples[i].weight *= tuning.skinWeight }
    }

    private static func median(_ values: [SIMD3<Float>]) -> SIMD3<Float> {
        guard !values.isEmpty else { return .zero }
        func med(_ k: Int) -> Float {
            let sorted = values.map { $0[k] }.sorted()
            return sorted[sorted.count / 2]
        }
        return SIMD3(med(0), med(1), med(2))
    }

    // MARK: Shading-invariant clustering

    /// Clusters with lightness down-weighted, then merges clusters that share a chromaticity (the
    /// same fabric in light and shadow). Each merged cluster is represented by the median chroma of
    /// its pixels and an upper-middle lightness (shadows dominate fabric shading).
    private static func mergedClusters(_ samples: [Sample]) -> [Cluster] {
        let t = tuning
        let scale = SIMD3<Float>(t.lightnessWeight, 1, 1)
        let scaled = samples.map { Sample(lab: $0.lab * scale, weight: $0.weight) }
        let (centers, assignment) = kMeansAssign(scaled, k: 6, iterations: 14)
        var groups = Array(0..<centers.count)
        func root(_ i: Int) -> Int { var i = i; while groups[i] != i { i = groups[i] }; return i }
        if t.merge {
            for i in centers.indices {
                for j in centers.indices where j > i {
                    let a = centers[i], b = centers[j]
                    let ci = sqrt(a.y * a.y + a.z * a.z), cj = sqrt(b.y * b.y + b.z * b.z)
                    let chromaDistance = simd_distance(SIMD2(a.y, a.z), SIMD2(b.y, b.z))
                    let lightness = abs(a.x - b.x) / t.lightnessWeight
                    // Same chromaticity (or both neutral) and a lightness gap shading can explain.
                    let sameChroma = chromaDistance < t.mergeChromaDistance || (ci < t.neutralChroma && cj < t.neutralChroma)
                    if sameChroma && lightness < 38 { groups[root(j)] = root(i) }
                }
            }
        }
        var members: [Int: [Sample]] = [:]
        for (index, sample) in samples.enumerated() {
            members[root(assignment[index]), default: []].append(sample)
        }
        var clusters: [Cluster] = []
        for (_, list) in members {
            let weight = list.reduce(0) { $0 + $1.weight }
            guard weight > 0 else { continue }
            let l = weightedPercentile(list.map { ($0.lab.x, $0.weight) }, 0.6)
            let a = weightedPercentile(list.map { ($0.lab.y, $0.weight) }, 0.5)
            let b = weightedPercentile(list.map { ($0.lab.z, $0.weight) }, 0.5)
            clusters.append(Cluster(center: SIMD3(l, a, b), weight: weight))
        }
        return clusters.sorted { $0.weight > $1.weight }
    }

    private static func weightedPercentile(_ values: [(Float, Float)], _ p: Float) -> Float {
        let sorted = values.sorted { $0.0 < $1.0 }
        let total = sorted.reduce(0) { $0 + $1.1 }
        var acc: Float = 0
        for (value, weight) in sorted {
            acc += weight
            if acc >= total * p { return value }
        }
        return sorted.last?.0 ?? 0
    }

    private static func kMeansAssign(_ samples: [Sample], k: Int, iterations: Int) -> ([SIMD3<Float>], [Int]) {
        var centers: [SIMD3<Float>] = []
        var totalWeight: Float = 0
        var mean = SIMD3<Float>.zero
        for s in samples { mean += s.lab * s.weight; totalWeight += s.weight }
        mean /= max(totalWeight, 0.0001)
        if let first = samples.min(by: { simd_distance_squared($0.lab, mean) < simd_distance_squared($1.lab, mean) }) {
            centers.append(first.lab)
        }
        while centers.count < k {
            var best: (Float, SIMD3<Float>) = (-1, .zero)
            for s in samples {
                let d = centers.map { simd_distance_squared($0, s.lab) }.min()! * s.weight
                if d > best.0 { best = (d, s.lab) }
            }
            if best.0 <= 4 { break }
            centers.append(best.1)
        }
        var assignment = [Int](repeating: 0, count: samples.count)
        for _ in 0..<iterations {
            for (i, s) in samples.enumerated() {
                var bestIndex = 0
                var bestDistance = Float.greatestFiniteMagnitude
                for (j, c) in centers.enumerated() {
                    let d = simd_distance_squared(s.lab, c)
                    if d < bestDistance { bestDistance = d; bestIndex = j }
                }
                assignment[i] = bestIndex
            }
            var sums = [SIMD3<Float>](repeating: .zero, count: centers.count)
            var weights = [Float](repeating: 0, count: centers.count)
            for (i, s) in samples.enumerated() {
                sums[assignment[i]] += s.lab * s.weight
                weights[assignment[i]] += s.weight
            }
            for j in centers.indices where weights[j] > 0 { centers[j] = sums[j] / weights[j] }
        }
        return (centers, assignment)
    }

    struct Cluster { var center: SIMD3<Float>; var weight: Float }

    // MARK: Naming

    private static let references: [(ColorFamily, SIMD3<Float>)] = ColorFamily.allCases.flatMap { family in
        family.references.map { (family, srgbToLab($0)) }
    }

    static func family(for rgb: SIMD3<Float>) -> ColorFamily { family(forLab: srgbToLab(rgb)) }

    private static let neutrals: Set<ColorFamily> = [.black, .grey, .white]

    static func family(forLab lab: SIMD3<Float>) -> ColorFamily {
        var best: (ColorFamily, Float) = (.grey, .greatestFiniteMagnitude)
        // Practically colourless: only the neutrals compete (avoids a grey turning navy or brown).
        let chroma = sqrt(lab.y * lab.y + lab.z * lab.z)
        let neutralOnly = chroma < tuning.neutralChroma
        for (family, reference) in references where !neutralOnly || neutrals.contains(family) {
            let d = deltaE2000(lab, reference)
            if d < best.1 { best = (family, d) }
        }
        return best.0
    }

    // MARK: Colour science

    static func srgbToLab(_ c: SIMD3<Float>) -> SIMD3<Float> {
        func linear(_ v: Float) -> Float { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        let r = linear(c.x), g = linear(c.y), b = linear(c.z)
        let x = (0.4124564 * r + 0.3575761 * g + 0.1804375 * b) / 0.95047
        let y = (0.2126729 * r + 0.7151522 * g + 0.0721750 * b) / 1.0
        let z = (0.0193339 * r + 0.1191920 * g + 0.9503041 * b) / 1.08883
        func f(_ t: Float) -> Float { t > 0.008856 ? cbrt(t) : 7.787 * t + 16 / 116 }
        let fx = f(x), fy = f(y), fz = f(z)
        return SIMD3(116 * fy - 16, 500 * (fx - fy), 200 * (fy - fz))
    }

    static func labToSRGB(_ lab: SIMD3<Float>) -> SIMD3<Float> {
        let fy = (lab.x + 16) / 116, fx = fy + lab.y / 500, fz = fy - lab.z / 200
        func finv(_ t: Float) -> Float { let t3 = t * t * t; return t3 > 0.008856 ? t3 : (t - 16 / 116) / 7.787 }
        let x = finv(fx) * 0.95047, y = finv(fy), z = finv(fz) * 1.08883
        let r = 3.2404542 * x - 1.5371385 * y - 0.4985314 * z
        let g = -0.9692660 * x + 1.8760108 * y + 0.0415560 * z
        let b = 0.0556434 * x - 0.2040259 * y + 1.0572252 * z
        func gamma(_ v: Float) -> Float { v <= 0.0031308 ? 12.92 * v : 1.055 * pow(max(v, 0), 1 / 2.4) - 0.055 }
        return simd_clamp(SIMD3(gamma(r), gamma(g), gamma(b)), .zero, .one)
    }

    static func deltaE76(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> Float { simd_distance(a, b) }

    /// CIEDE2000 colour difference.
    static func deltaE2000(_ lab1: SIMD3<Float>, _ lab2: SIMD3<Float>) -> Float {
        let (l1, a1, b1) = (lab1.x, lab1.y, lab1.z)
        let (l2, a2, b2) = (lab2.x, lab2.y, lab2.z)
        let c1 = sqrt(a1 * a1 + b1 * b1), c2 = sqrt(a2 * a2 + b2 * b2)
        let cBar = (c1 + c2) / 2
        let cBar7 = pow(cBar, 7)
        let g = 0.5 * (1 - sqrt(cBar7 / (cBar7 + pow(25, 7))))
        let a1p = (1 + g) * a1, a2p = (1 + g) * a2
        let c1p = sqrt(a1p * a1p + b1 * b1), c2p = sqrt(a2p * a2p + b2 * b2)
        func hue(_ b: Float, _ a: Float) -> Float {
            if a == 0 && b == 0 { return 0 }
            let h = atan2(b, a) * 180 / .pi
            return h >= 0 ? h : h + 360
        }
        let h1p = hue(b1, a1p), h2p = hue(b2, a2p)
        let dLp = l2 - l1, dCp = c2p - c1p
        var dhp: Float = 0
        if c1p * c2p != 0 {
            dhp = h2p - h1p
            if dhp > 180 { dhp -= 360 } else if dhp < -180 { dhp += 360 }
        }
        let dHp = 2 * sqrt(c1p * c2p) * sin(dhp * .pi / 360)
        let lBarP = (l1 + l2) / 2, cBarP = (c1p + c2p) / 2
        var hBarP = h1p + h2p
        if c1p * c2p != 0 {
            if abs(h1p - h2p) > 180 { hBarP = (h1p + h2p < 360) ? (h1p + h2p + 360) / 2 : (h1p + h2p - 360) / 2 }
            else { hBarP = (h1p + h2p) / 2 }
        }
        let t = 1 - 0.17 * cos((hBarP - 30) * .pi / 180) + 0.24 * cos(2 * hBarP * .pi / 180)
            + 0.32 * cos((3 * hBarP + 6) * .pi / 180) - 0.20 * cos((4 * hBarP - 63) * .pi / 180)
        let dTheta = 30 * exp(-pow((hBarP - 275) / 25, 2))
        let cBarP7 = pow(cBarP, 7)
        let rc = 2 * sqrt(cBarP7 / (cBarP7 + pow(25, 7)))
        let sl = 1 + (0.015 * pow(lBarP - 50, 2)) / sqrt(20 + pow(lBarP - 50, 2))
        let sc = 1 + 0.045 * cBarP
        let sh = 1 + 0.015 * cBarP * t
        let rt = -sin(2 * dTheta * .pi / 180) * rc
        let lTerm = dLp / sl, cTerm = dCp / sc, hTerm = dHp / sh
        return sqrt(lTerm * lTerm + cTerm * cTerm + hTerm * hTerm + rt * cTerm * hTerm)
    }

    private static func smoothstep(_ e0: Float, _ e1: Float, _ x: Float) -> Float {
        let t = min(max((x - e0) / (e1 - e0), 0), 1)
        return t * t * (3 - 2 * t)
    }
}
