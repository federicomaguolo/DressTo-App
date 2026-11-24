// TextureBaker.swift
// Developer tool (not part of the app target).
// Procedurally generates the tileable PBR textures used by the Wardrobe RealityKit scenes,
// plus the image-based-lighting environment map. (The app icon is a designed artwork kept in
// Assets.xcassets/AppIcon.appiconset; this tool no longer generates it.)
//
// Build & run from the repository root:
//   swiftc -O Tools/TextureBaker.swift -o /tmp/texturebaker
//   /tmp/texturebaker Wardrobe/Resources/Textures
//
// Every texture is deterministic (fixed seeds) and seamlessly tileable.

import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

// MARK: - Math helpers

@inline(__always) func fract(_ x: Float) -> Float { x - x.rounded(.down) }
@inline(__always) func mix(_ a: Float, _ b: Float, _ t: Float) -> Float { a + (b - a) * t }
@inline(__always) func clamp01(_ x: Float) -> Float { min(max(x, 0), 1) }
@inline(__always) func smoothstep(_ e0: Float, _ e1: Float, _ x: Float) -> Float {
    let t = clamp01((x - e0) / (e1 - e0))
    return t * t * (3 - 2 * t)
}

struct RGB {
    var r: Float, g: Float, b: Float
    init(_ r: Float, _ g: Float, _ b: Float) { self.r = r; self.g = g; self.b = b }
    static func * (a: RGB, s: Float) -> RGB { RGB(a.r * s, a.g * s, a.b * s) }
    static func + (a: RGB, b: RGB) -> RGB { RGB(a.r + b.r, a.g + b.g, a.b + b.b) }
    func mixed(_ o: RGB, _ t: Float) -> RGB { RGB(mix(r, o.r, t), mix(g, o.g, t), mix(b, o.b, t)) }
}

// MARK: - Periodic value noise

struct Noise {
    let seed: UInt32

    @inline(__always) func hash(_ x: Int32, _ y: Int32) -> Float {
        var h = UInt32(bitPattern: x) &* 374_761_393
        h = h &+ UInt32(bitPattern: y) &* 668_265_263
        h = h &+ seed &* 2_246_822_519
        h = (h ^ (h >> 13)) &* 1_274_126_177
        h = h ^ (h >> 16)
        return Float(h & 0x00FF_FFFF) / Float(0x0100_0000)
    }

    @inline(__always) private func wrap(_ a: Int32, _ p: Int32) -> Int32 {
        let m = a % p
        return m < 0 ? m + p : m
    }

    /// Smooth value noise, periodic with period (px, py) lattice cells.
    func value(_ x: Float, _ y: Float, _ px: Int32, _ py: Int32) -> Float {
        let fx = x.rounded(.down), fy = y.rounded(.down)
        let xi = Int32(fx), yi = Int32(fy)
        let xf = x - fx, yf = y - fy
        let u = xf * xf * xf * (xf * (xf * 6 - 15) + 10)
        let v = yf * yf * yf * (yf * (yf * 6 - 15) + 10)
        let x0 = wrap(xi, px), x1 = wrap(xi + 1, px)
        let y0 = wrap(yi, py), y1 = wrap(yi + 1, py)
        let a = hash(x0, y0), b = hash(x1, y0), c = hash(x0, y1), d = hash(x1, y1)
        return mix(mix(a, b, u), mix(c, d, u), v)
    }

    /// Fractal noise over normalized tile coordinates (u, v in [0, 1)); tileable because
    /// every octave uses an integer frequency equal to its period.
    func fbm(_ u: Float, _ v: Float, fx: Int32, fy: Int32, octaves: Int, gain: Float = 0.5) -> Float {
        var sum: Float = 0, amp: Float = 0.5, norm: Float = 0
        var fx = fx, fy = fy
        for i in 0..<octaves {
            let n = Noise(seed: seed &+ UInt32(i) &* 7_919)
            sum += amp * n.value(u * Float(fx), v * Float(fy), fx, fy)
            norm += amp
            amp *= gain
            fx *= 2
            fy *= 2
        }
        return sum / norm
    }
}

// MARK: - Image buffers

/// RGBA8 buffer written concurrently through a raw pointer (each pixel is written by exactly one thread).
final class Bitmap: @unchecked Sendable {
    let width: Int, height: Int
    let buffer: UnsafeMutablePointer<UInt8>

    init(_ width: Int, _ height: Int) {
        self.width = width
        self.height = height
        buffer = .allocate(capacity: width * height * 4)
        buffer.initialize(repeating: 255, count: width * height * 4)
    }

    deinit { buffer.deallocate() }

    @inline(__always) func set(_ x: Int, _ y: Int, _ c: RGB, _ a: Float = 1) {
        let i = (y * width + x) * 4
        buffer[i] = UInt8(clamp01(c.r) * 255 + 0.5)
        buffer[i + 1] = UInt8(clamp01(c.g) * 255 + 0.5)
        buffer[i + 2] = UInt8(clamp01(c.b) * 255 + 0.5)
        buffer[i + 3] = UInt8(clamp01(a) * 255 + 0.5)
    }

    func cgImage(alpha: Bool) -> CGImage {
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        let info: CGImageAlphaInfo = alpha ? .last : .noneSkipLast
        let data = Data(bytes: buffer, count: width * height * 4)
        let provider = CGDataProvider(data: data as CFData)!
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                       bytesPerRow: width * 4, space: cs, bitmapInfo: CGBitmapInfo(rawValue: info.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)!
    }

    func write(to url: URL, alpha: Bool = false) {
        writePNG(cgImage(alpha: alpha), to: url)
    }
}

func writePNG(_ image: CGImage, to url: URL) {
    guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
        fatalError("Cannot write \(url.path)")
    }
    CGImageDestinationAddImage(dest, image, nil)
    CGImageDestinationFinalize(dest)
    print("  wrote \(url.lastPathComponent) (\(image.width)x\(image.height))")
}

/// Parallel per-pixel generation (rows are independent).
func generate(_ size: Int, _ heightSize: Int? = nil, _ body: (Int, Int, Float, Float) -> Void) {
    let h = heightSize ?? size
    DispatchQueue.concurrentPerform(iterations: h) { y in
        for x in 0..<size {
            body(x, y, (Float(x) + 0.5) / Float(size), (Float(y) + 0.5) / Float(h))
        }
    }
}

/// Height field -> tangent-space normal map (wrapping, so it stays tileable).
func normalMap(from heights: [Float], size: Int, strength: Float) -> Bitmap {
    let bmp = Bitmap(size, size)
    generate(size) { x, y, _, _ in
        func h(_ px: Int, _ py: Int) -> Float {
            heights[((py + size) % size) * size + ((px + size) % size)]
        }
        let dx = (h(x + 1, y) - h(x - 1, y)) * 0.5 * strength
        let dy = (h(x, y + 1) - h(x, y - 1)) * 0.5 * strength
        var n = (-dx, dy, Float(1))   // +V is "up" in texture space (image rows go down)
        let len = sqrtf(n.0 * n.0 + n.1 * n.1 + n.2 * n.2)
        n = (n.0 / len, n.1 / len, n.2 / len)
        bmp.set(x, y, RGB(n.0 * 0.5 + 0.5, n.1 * 0.5 + 0.5, n.2 * 0.5 + 0.5))
    }
    return bmp
}

func grayscale(_ values: [Float], size: Int) -> Bitmap {
    let bmp = Bitmap(size, size)
    generate(size) { x, y, _, _ in
        let v = values[y * size + x]
        bmp.set(x, y, RGB(v, v, v))
    }
    return bmp
}

// MARK: - Wood grain

struct WoodPalette {
    var dark: RGB, mid: RGB, light: RGB, accent: RGB
}

/// Returns (color, height, roughness) for a vertical-grain wood sample. `u` runs across the grain,
/// `v` along it. `ringCount` must be an integer for tileability.
func woodSample(u: Float, v: Float, seed: UInt32, ringCount: Float, palette: WoodPalette,
                poreDensity: Float = 1) -> (RGB, Float, Float) {
    // Mostly straight (rift-sawn) grain with long, gentle waves — what premium cabinetry uses.
    let warp = (Noise(seed: seed).fbm(u, v, fx: 2, fy: 1, octaves: 3) - 0.5) * 0.045
    let warpFine = (Noise(seed: seed + 1).fbm(u, v, fx: 7, fy: 2, octaves: 2) - 0.5) * 0.006
    let uu = u + warp + warpFine
    let ringJitter = (Noise(seed: seed + 2).fbm(u, v, fx: 3, fy: 1, octaves: 3) - 0.5) * 0.9
    let r = uu * ringCount + ringJitter
    let rf = fract(r)
    // Latewood band: sharp onset, long soft decay.
    let late = smoothstep(0.0, 0.06, rf) * (1 - smoothstep(0.06, 0.55, rf))
    let fiber = Noise(seed: seed + 3).fbm(fract(uu + 10), v, fx: 190, fy: 4, octaves: 3)
    let streak = Noise(seed: seed + 7).fbm(fract(uu + 10), v, fx: 48, fy: 2, octaves: 2)
    let poreN = Noise(seed: seed + 4).value(fract(uu + 10) * 520, v * 36, 520, 36)
    let pore = smoothstep(0.80 - 0.06 * poreDensity, 0.93, poreN)
    let tone = Noise(seed: seed + 5).fbm(u, v, fx: 2, fy: 1, octaves: 4)
    let accentMask = smoothstep(0.55, 0.78, Noise(seed: seed + 6).fbm(u, v, fx: 3, fy: 1, octaves: 3))

    var c = palette.mid.mixed(palette.light, clamp01(fiber * 0.45 + streak * 0.35 + (tone - 0.5) * 0.8))
    c = c.mixed(palette.accent, accentMask * 0.35)
    c = c.mixed(palette.dark, clamp01(late * 0.42 + pore * 0.40 + (0.5 - streak) * 0.25))
    let height = late * 0.55 + fiber * 0.3 - pore * 0.6
    let rough = 0.40 + pore * 0.25 - late * 0.05
    return (c, height, rough)
}

// MARK: - Texture recipes

let walnutPalette = WoodPalette(dark: RGB(0.135, 0.085, 0.058), mid: RGB(0.255, 0.168, 0.115),
                                light: RGB(0.37, 0.25, 0.17), accent: RGB(0.26, 0.17, 0.155))

func bakeWalnut(_ dir: URL) {
    let size = 1024
    let albedo = Bitmap(size, size)
    var heights = [Float](repeating: 0, count: size * size)
    var rough = [Float](repeating: 0, count: size * size)
    heights.withUnsafeMutableBufferPointer { hp in
        rough.withUnsafeMutableBufferPointer { rp in
            let hptr = hp, rptr = rp
            generate(size) { x, y, u, v in
                let (c, h, r) = woodSample(u: u, v: v, seed: 101, ringCount: 22, palette: walnutPalette)
                albedo.set(x, y, c)
                hptr[y * size + x] = h
                rptr[y * size + x] = r
            }
        }
    }
    albedo.write(to: dir.appendingPathComponent("walnut_albedo.png"))
    normalMap(from: heights, size: size, strength: 2.2).write(to: dir.appendingPathComponent("walnut_normal.png"))
    grayscale(rough, size: size).write(to: dir.appendingPathComponent("walnut_roughness.png"))
}

func bakeOakFloor(_ dir: URL) {
    let size = 1024
    let lanes: Float = 12          // plank lanes across the tile (0.2 m planks at 2.4 m per tile)
    // Pale, slightly grey white-washed oak (greige rather than honey).
    let palette = WoodPalette(dark: RGB(0.60, 0.555, 0.50), mid: RGB(0.78, 0.735, 0.675),
                              light: RGB(0.855, 0.82, 0.765), accent: RGB(0.74, 0.71, 0.67))
    let albedo = Bitmap(size, size)
    var heights = [Float](repeating: 0, count: size * size)
    var rough = [Float](repeating: 0, count: size * size)
    let hashN = Noise(seed: 909)
    heights.withUnsafeMutableBufferPointer { hp in
        rough.withUnsafeMutableBufferPointer { rp in
            let hptr = hp, rptr = rp
            generate(size) { x, y, u, v in
                let laneF = u * lanes
                let lane = Int32(laneF.rounded(.down))
                let inLane = laneF - Float(lane)
                // One or two butt joints per lane per tile. The plank after the last joint wraps
                // across the tile edge into the first one, so it shares segment 0.
                let j1 = hashN.hash(lane, 1)
                let twoJoints = hashN.hash(lane, 3) > 0.45
                let j2 = fract(j1 + 0.35 + hashN.hash(lane, 2) * 0.3)
                let lo = twoJoints ? min(j1, j2) : j1
                let hi = twoJoints ? max(j1, j2) : 2
                let segment: Int32 = (twoJoints && v >= lo && v < hi) ? 1 : 0
                var distJoint = min(abs(v - j1), 1 - abs(v - j1))
                if twoJoints { distJoint = min(distJoint, min(abs(v - j2), 1 - abs(v - j2))) }
                let plankSeed = UInt32(bitPattern: lane &* 31 &+ segment &* 7 &+ 3)
                let shift = hashN.hash(lane, 10 + segment)
                let toneShift = (hashN.hash(lane, 20 + segment) - 0.5) * 0.10
                let (c0, h0, r0) = woodSample(u: fract(inLane * 0.18 + shift), v: v, seed: 500 + plankSeed % 5,
                                              ringCount: 9, palette: palette, poreDensity: 0.6)
                var c = c0 * (1 + toneShift)
                // Seams between lanes and at butt joints.
                let seamU = min(inLane, 1 - inLane) * (Float(size) / lanes)  // px to lane edge
                let seamV = distJoint * Float(size)
                let seam = max(1 - smoothstep(0.0, 1.6, seamU), 1 - smoothstep(0.0, 1.6, seamV))
                c = c.mixed(RGB(0.30, 0.25, 0.20), seam * 0.75)
                albedo.set(x, y, c)
                hptr[y * size + x] = h0 * 0.35 - seam * 1.2
                rptr[y * size + x] = 0.55 + r0 * 0.2 + seam * 0.2
            }
        }
    }
    albedo.write(to: dir.appendingPathComponent("oak_floor_albedo.png"))
    normalMap(from: heights, size: size, strength: 2.0).write(to: dir.appendingPathComponent("oak_floor_normal.png"))
    grayscale(rough, size: size).write(to: dir.appendingPathComponent("oak_floor_roughness.png"))
}

func bakePlaster(_ dir: URL) {
    let size = 1024
    let albedo = Bitmap(size, size)
    var heights = [Float](repeating: 0, count: size * size)
    heights.withUnsafeMutableBufferPointer { hp in
        let hptr = hp
        generate(size) { x, y, u, v in
            let mottle = Noise(seed: 201).fbm(u, v, fx: 3, fy: 3, octaves: 6)
            let trowel = Noise(seed: 202).fbm(u, v, fx: 6, fy: 14, octaves: 4)
            let grain = Noise(seed: 203).value(u * 512, v * 512, 512, 512)
            let base: Float = 0.93 + (mottle - 0.5) * 0.06 + (grain - 0.5) * 0.018
            albedo.set(x, y, RGB(base, base * 0.992, base * 0.978))
            hptr[y * size + x] = trowel * 0.5 + grain * 0.12 + mottle * 0.3
        }
    }
    albedo.write(to: dir.appendingPathComponent("plaster_albedo.png"))
    normalMap(from: heights, size: size, strength: 1.4).write(to: dir.appendingPathComponent("plaster_normal.png"))
}

func bakeLinen(_ dir: URL) {
    let size = 512
    let threads: Float = 72
    let albedo = Bitmap(size, size)
    var heights = [Float](repeating: 0, count: size * size)
    heights.withUnsafeMutableBufferPointer { hp in
        let hptr = hp
        generate(size) { x, y, u, v in
            let tu = u * threads, tv = v * threads
            let cu = tu.rounded(.down), cv = tv.rounded(.down)
            let fu = tu - cu, fv = tv - cv
            let over = (Int(cu) + Int(cv)) % 2 == 0
            // Slubs: thickness variation along each thread.
            let slubH = Noise(seed: 301).value(cu, v * 9, Int32(threads), 9)
            let slubV = Noise(seed: 302).value(u * 9, cv, 9, Int32(threads))
            let warpProfile = sinf(Float.pi * fu)    // vertical thread cross-section
            let weftProfile = sinf(Float.pi * fv)    // horizontal thread cross-section
            let h = over ? (0.6 + 0.4 * warpProfile) * (0.85 + 0.3 * slubH) : (0.6 + 0.4 * weftProfile) * (0.85 + 0.3 * slubV)
            let gap = over ? (1 - weftProfile) * 0.25 : (1 - warpProfile) * 0.25
            let tone = 0.86 + (over ? slubH : slubV) * 0.10 - gap * 0.35
            let mottle = Noise(seed: 303).fbm(u, v, fx: 4, fy: 4, octaves: 4)
            let t = tone + (mottle - 0.5) * 0.05
            albedo.set(x, y, RGB(t, t * 0.985, t * 0.965))
            hptr[y * size + x] = h - gap
        }
    }
    albedo.write(to: dir.appendingPathComponent("linen_albedo.png"))
    normalMap(from: heights, size: size, strength: 3.5).write(to: dir.appendingPathComponent("linen_normal.png"))
}

func bakeUpholstery(_ dir: URL) {
    let size = 512
    let diamonds: Float = 2
    let albedo = Bitmap(size, size)
    var heights = [Float](repeating: 0, count: size * size)
    heights.withUnsafeMutableBufferPointer { hp in
        let hptr = hp
        generate(size) { x, y, u, v in
            let a = fract((u + v) * diamonds), b = fract((u - v + 2) * diamonds)
            var pillow = sinf(Float.pi * a) * sinf(Float.pi * b)
            pillow = powf(max(pillow, 0), 0.55)
            // Buttons sit at the diamond vertices.
            let da = min(a, 1 - a), db = min(b, 1 - b)
            let buttonDist = sqrtf(da * da + db * db)
            let button = 1 - smoothstep(0.035, 0.05, buttonDist)
            // Boucle: curly high-frequency texture.
            let curl = Noise(seed: 401).fbm(u, v, fx: 96, fy: 96, octaves: 2)
            let seam = 1 - smoothstep(0.0, 0.035, min(da, db))
            var tone = 0.94 - seam * 0.26 - (1 - pillow) * 0.10 + (curl - 0.5) * 0.07
            tone = mix(tone, 0.58, button)
            albedo.set(x, y, RGB(tone, tone * 0.985, tone * 0.96))
            hptr[y * size + x] = pillow * 1.0 + curl * 0.10 - button * 0.4
        }
    }
    albedo.write(to: dir.appendingPathComponent("upholstery_albedo.png"))
    normalMap(from: heights, size: size, strength: 6.0).write(to: dir.appendingPathComponent("upholstery_normal.png"))
}

func bakeVelvet(_ dir: URL) {
    let size = 256
    let albedo = Bitmap(size, size)
    generate(size) { x, y, u, v in
        let n = Noise(seed: 501).fbm(u, v, fx: 8, fy: 8, octaves: 5)
        let fine = Noise(seed: 502).value(u * 128, v * 128, 128, 128)
        let t = 0.88 + (n - 0.5) * 0.12 + (fine - 0.5) * 0.05
        albedo.set(x, y, RGB(t, t * 0.97, t * 0.95))
    }
    albedo.write(to: dir.appendingPathComponent("velvet_albedo.png"))
}

func bakeBrushedMetal(_ dir: URL) {
    let size = 256
    var heights = [Float](repeating: 0, count: size * size)
    heights.withUnsafeMutableBufferPointer { hp in
        let hptr = hp
        generate(size) { x, y, u, v in
            hptr[y * size + x] = Noise(seed: 601).fbm(u, v, fx: 2, fy: 128, octaves: 3)
        }
    }
    normalMap(from: heights, size: size, strength: 1.2).write(to: dir.appendingPathComponent("brushed_normal.png"))
}

// MARK: - Shadows, occlusion and light decals (alpha textures)

func bakeDecals(_ dir: URL) {
    // Soft rounded-rectangle contact shadow (for furniture standing on the floor).
    do {
        let size = 256
        let bmp = Bitmap(size, size)
        generate(size) { x, y, u, v in
            let px = abs(u * 2 - 1), py = abs(v * 2 - 1)
            let d = powf(powf(px, 4) + powf(py, 4), 0.25)
            let a = powf(1 - smoothstep(0.35, 1.0, d), 1.6) * 0.92
            bmp.set(x, y, RGB(0, 0, 0), a)
        }
        bmp.write(to: dir.appendingPathComponent("shadow_soft.png"), alpha: true)
    }
    // Cavity occlusion: dark near the edges of a recessed box face.
    do {
        let size = 256
        let bmp = Bitmap(size, size)
        generate(size) { x, y, u, v in
            let dx = min(u, 1 - u), dy = min(v, 1 - v)
            let ex = 0.55 * expf(-dx / 0.07), ey = 0.55 * expf(-dy / 0.09)
            let top = 0.25 * expf(-v / 0.25)   // extra soft shadow under the top panel
            let a = 1 - (1 - ex) * (1 - ey) * (1 - top)
            bmp.set(x, y, RGB(0, 0, 0), a)
        }
        bmp.write(to: dir.appendingPathComponent("ao_cavity.png"), alpha: true)
    }
    // Linear contact strip (floor/wall and plinth junctions). Dark at v = 1 (contact edge).
    do {
        let w = 64, h = 256
        let bmp = Bitmap(w, h)
        generate(w, h) { x, y, _, v in
            let d = 1 - v
            let a = 0.62 * expf(-d / 0.22)
            bmp.set(x, y, RGB(0, 0, 0), a)
        }
        bmp.write(to: dir.appendingPathComponent("ao_strip.png"), alpha: true)
    }
    // Warm halo cast on the ceiling around the round light.
    do {
        let size = 512
        let bmp = Bitmap(size, size)
        generate(size) { x, y, u, v in
            let dx = u * 2 - 1, dy = v * 2 - 1
            let r = sqrtf(dx * dx + dy * dy)
            let a = powf(1 - smoothstep(0.0, 1.0, r), 2.2) * 0.75
            bmp.set(x, y, RGB(1.0, 0.86, 0.62), a)
        }
        bmp.write(to: dir.appendingPathComponent("light_halo.png"), alpha: true)
    }
    // Light pool on the floor under the ceiling light.
    do {
        let size = 512
        let bmp = Bitmap(size, size)
        generate(size) { x, y, u, v in
            let dx = u * 2 - 1, dy = v * 2 - 1
            let r = sqrtf(dx * dx + dy * dy)
            let a = powf(1 - smoothstep(0.0, 1.0, r), 1.8) * 0.35
            bmp.set(x, y, RGB(1.0, 0.92, 0.78), a)
        }
        bmp.write(to: dir.appendingPathComponent("light_pool.png"), alpha: true)
    }
}

// MARK: - Image based lighting (equirectangular)

func bakeEnvironment(_ dir: URL) {
    let w = 1024, h = 512
    let bmp = Bitmap(w, h)
    generate(w, h) { x, y, u, v in
        let elevation = (0.5 - v) * Float.pi          // +pi/2 = zenith
        let azimuth = u * 2 * Float.pi
        let e = elevation / (Float.pi / 2)              // -1...1
        // Ceiling with a large warm disc light at the zenith.
        let ceiling = RGB(0.86, 0.80, 0.72)
        let lightDisc = RGB(1.0, 0.93, 0.78)
        let zen = smoothstep(0.72, 0.86, e)
        var c = ceiling.mixed(lightDisc, zen)
        // Walls: alternating walnut cabinetry and greige plaster around the horizon.
        let cabinets = smoothstep(0.42, 0.30, e) * smoothstep(-0.28, -0.12, e)
        let stripe = 0.5 + 0.5 * sinf(azimuth * 9)
        let walnut = RGB(0.22, 0.15, 0.10).mixed(RGB(0.30, 0.21, 0.15), stripe)
        let wall = RGB(0.74, 0.69, 0.62)
        let wallMix = smoothstep(0.65, 0.35, e)
        c = c.mixed(wall, wallMix)
        c = c.mixed(walnut, cabinets * 0.85)
        // Brass glints.
        let glint = smoothstep(0.985, 1.0, 0.5 + 0.5 * sinf(azimuth * 18)) * cabinets
        c = c.mixed(RGB(0.95, 0.78, 0.45), glint * 0.6)
        // Floor.
        let floor = RGB(0.58, 0.51, 0.43).mixed(RGB(0.42, 0.36, 0.30), smoothstep(-0.4, -1.0, e))
        c = c.mixed(floor, smoothstep(-0.12, -0.3, e))
        bmp.set(x, y, c)
    }
    bmp.write(to: dir.appendingPathComponent("environment_closet.png"))
}

// MARK: - Main

let args = CommandLine.arguments
guard args.count >= 2 else {
    print("usage: texturebaker <textureOutputDir>")
    exit(1)
}
let textureDir = URL(fileURLWithPath: args[1], isDirectory: true)
try? FileManager.default.createDirectory(at: textureDir, withIntermediateDirectories: true)

let start = Date()
print("Baking walnut…"); bakeWalnut(textureDir)
print("Baking oak floor…"); bakeOakFloor(textureDir)
print("Baking plaster…"); bakePlaster(textureDir)
print("Baking linen…"); bakeLinen(textureDir)
print("Baking upholstery…"); bakeUpholstery(textureDir)
print("Baking velvet…"); bakeVelvet(textureDir)
print("Baking brushed metal…"); bakeBrushedMetal(textureDir)
print("Baking decals…"); bakeDecals(textureDir)
print("Baking environment…"); bakeEnvironment(textureDir)
print(String(format: "Done in %.1fs", Date().timeIntervalSince(start)))
