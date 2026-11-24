import Foundation
import RealityKit
import simd

nonisolated enum MeshAxis: Int, Sendable {
    case x = 0, y = 1, z = 2

    var unit: SIMD3<Float> {
        switch self {
        case .x: [1, 0, 0]
        case .y: [0, 1, 0]
        case .z: [0, 0, 1]
        }
    }
}

/// World-scaled planar texture mapping. `grain` is the local axis that the texture's V direction
/// (the wood grain in our textures) follows; `scale` is the number of meters covered by one tile.
nonisolated struct UVMapping: Sendable {
    var scale: Float = 1
    var grain: MeshAxis = .y
    var offset: SIMD2<Float> = .zero

    init(scale: Float = 1, grain: MeshAxis = .y, offset: SIMD2<Float> = .zero) {
        self.scale = scale
        self.grain = grain
        self.offset = offset
    }
}

/// Accumulates real furniture geometry (beveled panels, lathe-turned knobs, rails…) into a single
/// mesh with normals, tangents and world-scaled UVs, so a whole carcass renders as one draw call
/// per material and edges catch the light like real cabinetry instead of looking like primitives.
nonisolated struct MeshBuilder {
    private(set) var positions: [SIMD3<Float>] = []
    private(set) var normals: [SIMD3<Float>] = []
    private(set) var tangents: [SIMD3<Float>] = []
    private(set) var bitangents: [SIMD3<Float>] = []
    private(set) var uvs: [SIMD2<Float>] = []
    private(set) var indices: [UInt32] = []

    var isEmpty: Bool { indices.isEmpty }

    // MARK: Primitives

    private mutating func vertex(_ p: SIMD3<Float>, _ n: SIMD3<Float>, _ t: SIMD3<Float>, _ b: SIMD3<Float>,
                                 _ uv: SIMD2<Float>) -> UInt32 {
        positions.append(p)
        normals.append(n)
        tangents.append(t)
        bitangents.append(b)
        uvs.append(uv)
        return UInt32(positions.count - 1)
    }

    /// Adds a triangle, fixing the winding so it is front-facing (counter-clockwise) along `faceNormal`.
    private mutating func triangle(_ a: UInt32, _ b: UInt32, _ c: UInt32, faceNormal: SIMD3<Float>) {
        let pa = positions[Int(a)], pb = positions[Int(b)], pc = positions[Int(c)]
        let geometric = simd_cross(pb - pa, pc - pa)
        if simd_dot(geometric, faceNormal) >= 0 {
            indices.append(contentsOf: [a, b, c])
        } else {
            indices.append(contentsOf: [a, c, b])
        }
    }

    /// Flat quad (corners in order around the perimeter) with explicit UVs.
    mutating func quad(_ p: [SIMD3<Float>], uv: [SIMD2<Float>], normal: SIMD3<Float>,
                       tangent: SIMD3<Float>, bitangent: SIMD3<Float>, transform: simd_float4x4 = matrix_identity_float4x4) {
        let n = simd_normalize(transform.transformDirection(normal))
        let t = simd_normalize(transform.transformDirection(tangent))
        let b = simd_normalize(transform.transformDirection(bitangent))
        let i = (0..<4).map { vertex(transform.transformPoint(p[$0]), n, t, b, uv[$0]) }
        triangle(i[0], i[1], i[2], faceNormal: n)
        triangle(i[0], i[2], i[3], faceNormal: n)
    }

    /// A horizontal or vertical rectangle facing `normal`, UV-mapped in meters.
    mutating func plane(center: SIMD3<Float>, size: SIMD2<Float>, normal: MeshAxis, flip: Bool = false,
                        uv: UVMapping = UVMapping(), transform: simd_float4x4 = matrix_identity_float4x4) {
        let (uAxis, vAxis) = Self.inPlaneAxes(normal: normal, grain: uv.grain)
        let n = normal.unit * (flip ? -1 : 1)
        var uDir = uAxis.unit, vDir = vAxis.unit
        if simd_dot(simd_cross(uDir, vDir), n) < 0 { uDir = -uDir }
        let hu = size.x / 2, hv = size.y / 2
        // `size.x` spans the u axis, `size.y` the v axis.
        let corners: [SIMD3<Float>] = [
            center - uDir * hu - vDir * hv,
            center + uDir * hu - vDir * hv,
            center + uDir * hu + vDir * hv,
            center - uDir * hu + vDir * hv
        ]
        let uvs = corners.map { p -> SIMD2<Float> in
            let local = p - center
            return SIMD2(simd_dot(local, uDir) + hu, simd_dot(local, vDir) + hv) / uv.scale + uv.offset
        }
        quad(corners, uv: uvs, normal: n, tangent: uDir, bitangent: vDir, transform: transform)
    }

    // MARK: Beveled box

    /// A box with chamfered edges. `transform` places the box (its center is the local origin).
    mutating func box(size: SIMD3<Float>, bevel: Float = 0.002, uv: UVMapping = UVMapping(),
                      transform: simd_float4x4 = matrix_identity_float4x4) {
        let h = size / 2
        let b = max(0, min(bevel, min(h.x, min(h.y, h.z)) * 0.45))
        let inner = h - SIMD3<Float>(repeating: b)

        func uvFor(_ p: SIMD3<Float>, faceAxis: MeshAxis, sign: Float) -> (SIMD2<Float>, SIMD3<Float>, SIMD3<Float>) {
            let (uA, vA) = Self.inPlaneAxes(normal: faceAxis, grain: uv.grain)
            var uDir = uA.unit, vDir = vA.unit
            let n = faceAxis.unit * sign
            if simd_dot(simd_cross(uDir, vDir), n) < 0 { uDir = -uDir }
            let rel = p + h   // measure from the min corner
            let u = simd_dot(rel, uDir), v = simd_dot(rel, vDir)
            return (SIMD2(u, v) / uv.scale + uv.offset, uDir, vDir)
        }

        // Six main faces.
        for axis in [MeshAxis.x, .y, .z] {
            for sign: Float in [-1, 1] {
                let (ua, va) = Self.inPlaneAxes(normal: axis, grain: .y)
                let a = ua.rawValue, c = va.rawValue
                var corners: [SIMD3<Float>] = []
                for (su, sv): (Float, Float) in [(-1, -1), (1, -1), (1, 1), (-1, 1)] {
                    var p = SIMD3<Float>.zero
                    p[axis.rawValue] = h[axis.rawValue] * sign
                    p[a] = inner[a] * su
                    p[c] = inner[c] * sv
                    corners.append(p)
                }
                let mapped = corners.map { uvFor($0, faceAxis: axis, sign: sign) }
                quad(corners, uv: mapped.map(\.0), normal: axis.unit * sign,
                     tangent: mapped[0].1, bitangent: mapped[0].2, transform: transform)
            }
        }

        guard b > 0 else { return }

        // Twelve chamfered edges.
        let axes: [MeshAxis] = [.x, .y, .z]
        for i in 0..<3 {
            for j in (i + 1)..<3 {
                let A = axes[i], B = axes[j]
                let C = axes[3 - i - j]
                for sA: Float in [-1, 1] {
                    for sB: Float in [-1, 1] {
                        var corners: [SIMD3<Float>] = []
                        for (onA, sC): (Bool, Float) in [(true, -1), (true, 1), (false, 1), (false, -1)] {
                            var p = SIMD3<Float>.zero
                            p[A.rawValue] = sA * (onA ? h[A.rawValue] : inner[A.rawValue])
                            p[B.rawValue] = sB * (onA ? inner[B.rawValue] : h[B.rawValue])
                            p[C.rawValue] = sC * inner[C.rawValue]
                            corners.append(p)
                        }
                        let n = simd_normalize(A.unit * sA + B.unit * sB)
                        let mapped = corners.map { uvFor($0, faceAxis: A, sign: sA) }
                        quad(corners, uv: mapped.map(\.0), normal: n,
                             tangent: mapped[0].1, bitangent: mapped[0].2, transform: transform)
                    }
                }
            }
        }

        // Eight corner triangles.
        for sx: Float in [-1, 1] {
            for sy: Float in [-1, 1] {
                for sz: Float in [-1, 1] {
                    let p1 = SIMD3<Float>(sx * h.x, sy * inner.y, sz * inner.z)
                    let p2 = SIMD3<Float>(sx * inner.x, sy * h.y, sz * inner.z)
                    let p3 = SIMD3<Float>(sx * inner.x, sy * inner.y, sz * h.z)
                    let n = simd_normalize(SIMD3<Float>(sx, sy, sz))
                    let m1 = uvFor(p1, faceAxis: .x, sign: sx)
                    let m2 = uvFor(p2, faceAxis: .x, sign: sx)
                    let m3 = uvFor(p3, faceAxis: .x, sign: sx)
                    let wn = simd_normalize(transform.transformDirection(n))
                    let t = simd_normalize(transform.transformDirection(m1.1))
                    let bt = simd_normalize(transform.transformDirection(m1.2))
                    let i1 = vertex(transform.transformPoint(p1), wn, t, bt, m1.0)
                    let i2 = vertex(transform.transformPoint(p2), wn, t, bt, m2.0)
                    let i3 = vertex(transform.transformPoint(p3), wn, t, bt, m3.0)
                    triangle(i1, i2, i3, faceNormal: wn)
                }
            }
        }
    }

    /// Box given by min/max corners in the builder's space.
    mutating func box(min lo: SIMD3<Float>, max hi: SIMD3<Float>, bevel: Float = 0.002, uv: UVMapping = UVMapping(),
                      transform: simd_float4x4 = matrix_identity_float4x4) {
        let size = hi - lo
        guard size.x > 0.0001, size.y > 0.0001, size.z > 0.0001 else { return }
        let center = (lo + hi) / 2
        box(size: size, bevel: bevel, uv: uv, transform: transform * translation(center))
    }

    // MARK: Surfaces of revolution

    /// Revolves a (radius, height) profile around the local Y axis — used for knobs, posts and finials.
    mutating func lathe(profile: [SIMD2<Float>], segments: Int = 24, uvScale: Float = 0.1,
                        transform: simd_float4x4 = matrix_identity_float4x4) {
        guard profile.count >= 2 else { return }
        var profileNormals: [SIMD2<Float>] = []
        for i in 0..<profile.count {
            let prev = profile[max(0, i - 1)], next = profile[min(profile.count - 1, i + 1)]
            var t = next - prev
            if simd_length(t) < 1e-6 { t = [0, 1] }
            t = simd_normalize(t)
            profileNormals.append(SIMD2(t.y, -t.x))   // outward for a profile running bottom → top
        }
        var arc: [Float] = [0]
        for i in 1..<profile.count { arc.append(arc[i - 1] + simd_length(profile[i] - profile[i - 1])) }

        var ring: [[UInt32]] = []
        for i in 0..<profile.count {
            var row: [UInt32] = []
            for s in 0...segments {
                let phi = Float(s) / Float(segments) * 2 * .pi
                let c = cos(phi), sn = sin(phi)
                let p = SIMD3<Float>(profile[i].x * c, profile[i].y, profile[i].x * sn)
                var n = SIMD3<Float>(profileNormals[i].x * c, profileNormals[i].y, profileNormals[i].x * sn)
                if simd_length(n) < 1e-5 { n = [0, 1, 0] }
                let tangent = SIMD3<Float>(-sn, 0, c)
                let bitangent = simd_normalize(simd_cross(simd_normalize(n), tangent))
                let uv = SIMD2<Float>(Float(s) / Float(segments) * 2 * .pi * max(profile[i].x, 0.001), arc[i]) / uvScale
                row.append(vertex(transform.transformPoint(p),
                                  simd_normalize(transform.transformDirection(simd_normalize(n))),
                                  simd_normalize(transform.transformDirection(tangent)),
                                  simd_normalize(transform.transformDirection(bitangent)), uv))
            }
            ring.append(row)
        }
        for i in 0..<(profile.count - 1) {
            for s in 0..<segments {
                let a = ring[i][s], b = ring[i][s + 1], c = ring[i + 1][s + 1], d = ring[i + 1][s]
                // Orient by the averaged vertex normals (robust for flat discs and caps too).
                var fn = normals[Int(a)] + normals[Int(b)] + normals[Int(c)] + normals[Int(d)]
                if simd_length(fn) < 1e-6 { fn = normals[Int(a)] }
                fn = simd_normalize(fn)
                triangle(a, b, c, faceNormal: fn)
                triangle(a, c, d, faceNormal: fn)
            }
        }
    }

    /// Cylinder between two points (rails, posts, hanger hooks).
    mutating func cylinder(from a: SIMD3<Float>, to b: SIMD3<Float>, radius: Float, segments: Int = 18,
                           capped: Bool = true, uvScale: Float = 0.2) {
        let axis = b - a
        let length = simd_length(axis)
        guard length > 1e-5 else { return }
        let dir = axis / length
        // Orthonormal frame with local Y = dir.
        let helper: SIMD3<Float> = abs(dir.y) < 0.95 ? [0, 1, 0] : [1, 0, 0]
        let x = simd_normalize(simd_cross(helper, dir))
        let z = simd_cross(x, dir)
        var m = matrix_identity_float4x4
        m.columns.0 = SIMD4(x, 0)
        m.columns.1 = SIMD4(dir, 0)
        m.columns.2 = SIMD4(z, 0)
        m.columns.3 = SIMD4(a, 1)
        var profile: [SIMD2<Float>] = []
        if capped { profile.append([0, 0]); profile.append([radius * 0.92, 0]) }
        profile.append([radius, radius * 0.08])
        profile.append([radius, length - radius * 0.08])
        if capped { profile.append([radius * 0.92, length]); profile.append([0, length]) }
        lathe(profile: profile, segments: segments, uvScale: uvScale, transform: m)
    }

    /// Ellipsoid (used for knob heads and tufting buttons).
    mutating func ellipsoid(center: SIMD3<Float>, radii: SIMD3<Float>, segments: Int = 20, rings: Int = 12) {
        var profile: [SIMD2<Float>] = []
        for i in 0...rings {
            let theta = Float(i) / Float(rings) * .pi - .pi / 2
            profile.append([cos(theta), sin(theta)])
        }
        let m = translation(center) * simd_float4x4(diagonal: SIMD4(radii.x, radii.y, radii.z, 1))
        let start = positions.count
        lathe(profile: profile, segments: segments, uvScale: 0.05, transform: m)
        // The lathe transformed unit-sphere normals by the (non-uniform) scale; the correct normal
        // transform is the inverse transpose, i.e. divide by radii² before renormalising.
        for i in start..<normals.count {
            normals[i] = simd_normalize(normals[i] / (radii * radii))
        }
    }

    // MARK: Utilities

    static func inPlaneAxes(normal: MeshAxis, grain: MeshAxis) -> (u: MeshAxis, v: MeshAxis) {
        let others: [MeshAxis] = [MeshAxis.x, .y, .z].filter { $0 != normal }
        if grain != normal {
            let u = others.first { $0 != grain } ?? others[0]
            return (u, grain)
        }
        return (others[0], others[1])
    }

    /// Appends another builder's geometry.
    mutating func append(_ other: MeshBuilder) {
        let base = UInt32(positions.count)
        positions += other.positions
        normals += other.normals
        tangents += other.tangents
        bitangents += other.bitangents
        uvs += other.uvs
        indices += other.indices.map { $0 + base }
    }

    @MainActor
    func makeMesh(name: String = "mesh") throws -> MeshResource {
        var descriptor = MeshDescriptor(name: name)
        descriptor.positions = MeshBuffers.Positions(positions)
        descriptor.normals = MeshBuffers.Normals(normals)
        descriptor.tangents = MeshBuffers.Tangents(tangents)
        descriptor.bitangents = MeshBuffers.Tangents(bitangents)
        descriptor.textureCoordinates = MeshBuffers.TextureCoordinates(uvs)
        descriptor.primitives = .triangles(indices)
        return try MeshResource.generate(from: [descriptor])
    }

    /// Convenience: a ModelEntity for this geometry, or nil when empty.
    @MainActor
    func makeEntity(name: String, material: any Material) -> ModelEntity? {
        guard !isEmpty, let mesh = try? makeMesh(name: name) else { return nil }
        let entity = ModelEntity(mesh: mesh, materials: [material])
        entity.name = name
        return entity
    }
}
