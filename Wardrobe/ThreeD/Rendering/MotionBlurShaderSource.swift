import Foundation

/// Metal source for the camera motion-blur pass. Compiled at runtime with
/// `MTLDevice.makeLibrary(source:options:)`, so the project needs no offline Metal toolchain.
nonisolated enum MotionBlurShaderSource {
    static let source = #"""
#include <metal_stdlib>
using namespace metal;

// Camera motion blur applied by RealityView's custom post-processing while the viewpoint moves.
// `velocity` is the screen-space blur vector (UV units, linear camera pan) and `zoom` adds a radial
// component for dolly moves toward a compartment.

struct WardrobeBlurParams {
    float2 velocity;
    float zoom;
    float samples;
};

struct WardrobeFullscreenOut {
    float4 position [[position]];
    float2 uv;
};

vertex WardrobeFullscreenOut wardrobe_fullscreen_vertex(uint vid [[vertex_id]]) {
    const float2 positions[3] = { float2(-1.0, -1.0), float2(3.0, -1.0), float2(-1.0, 3.0) };
    WardrobeFullscreenOut out;
    out.position = float4(positions[vid], 0.0, 1.0);
    out.uv = positions[vid] * float2(0.5, -0.5) + 0.5;
    return out;
}

static float4 wardrobe_blur(texture2d<float, access::sample> source, float2 uv, constant WardrobeBlurParams &p) {
    constexpr sampler s(address::clamp_to_edge, filter::linear);
    const int count = max(int(p.samples), 2);
    const float2 direction = p.velocity + (uv - 0.5) * p.zoom;
    float4 accumulated = 0.0;
    float weights = 0.0;
    for (int i = 0; i < count; i++) {
        const float t = float(i) / float(count - 1) - 0.5;
        const float w = 1.0 - abs(t) * 0.9;           // tent filter keeps edges soft
        accumulated += source.sample(s, uv + direction * t) * w;
        weights += w;
    }
    return accumulated / weights;
}

fragment float4 wardrobe_motion_blur_fragment(WardrobeFullscreenOut in [[stage_in]],
                                              texture2d<float, access::sample> source [[texture(0)]],
                                              constant WardrobeBlurParams &params [[buffer(0)]]) {
    return wardrobe_blur(source, in.uv, params);
}

kernel void wardrobe_motion_blur_kernel(texture2d<float, access::sample> source [[texture(0)]],
                                        texture2d<float, access::write> target [[texture(1)]],
                                        constant WardrobeBlurParams &params [[buffer(0)]],
                                        uint2 gid [[thread_position_in_grid]]) {
    if (gid.x >= target.get_width() || gid.y >= target.get_height()) { return; }
    const float2 uv = (float2(gid) + 0.5) / float2(target.get_width(), target.get_height());
    target.write(wardrobe_blur(source, uv, params), gid);
}
"""#
}
