import Foundation
import Metal
import RealityKit
import Synchronization

/// Thread-safe channel through which the main-thread camera rig tells the render thread how much
/// motion blur to apply this frame.
nonisolated final class MotionBlurState: Sendable {
    private let storage = Mutex<SIMD3<Float>>(.zero)   // (velocity.x, velocity.y, zoom)

    func set(velocity: SIMD2<Float>, zoom: Float) {
        storage.withLock { $0 = SIMD3(velocity.x, velocity.y, zoom) }
    }

    var current: SIMD3<Float> { storage.withLock { $0 } }
}

private nonisolated struct BlurParams {
    var velocity: SIMD2<Float>
    var zoom: Float
    var samples: Float
}

/// Owns the Metal pipelines. Accessed only from RealityKit's render callbacks.
nonisolated final class MotionBlurRenderer: @unchecked Sendable {
    let state: MotionBlurState
    private let lock = NSLock()
    private var library: (any MTLLibrary)?
    private var renderPipelines: [MTLPixelFormat: any MTLRenderPipelineState] = [:]
    private var computePipeline: (any MTLComputePipelineState)?

    init(state: MotionBlurState) {
        self.state = state
    }

    func prepare(device: any MTLDevice) {
        lock.lock(); defer { lock.unlock() }
        compileIfNeeded(device: device)
    }

    /// Compiles the shader source once (must be called with the lock held).
    private func compileIfNeeded(device: any MTLDevice) {
        guard library == nil else { return }
        library = try? device.makeLibrary(source: MotionBlurShaderSource.source, options: nil)
        if let library, let kernel = library.makeFunction(name: "wardrobe_motion_blur_kernel") {
            computePipeline = try? device.makeComputePipelineState(function: kernel)
        }
    }

    private func renderPipeline(device: any MTLDevice, format: MTLPixelFormat) -> (any MTLRenderPipelineState)? {
        if let cached = renderPipelines[format] { return cached }
        guard let library,
              let vertex = library.makeFunction(name: "wardrobe_fullscreen_vertex"),
              let fragment = library.makeFunction(name: "wardrobe_motion_blur_fragment") else { return nil }
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = vertex
        descriptor.fragmentFunction = fragment
        descriptor.colorAttachments[0].pixelFormat = format
        guard let pipeline = try? device.makeRenderPipelineState(descriptor: descriptor) else { return nil }
        renderPipelines[format] = pipeline
        return pipeline
    }

    func encode(_ context: borrowing PostProcessEffectContext<any MTLCommandBuffer>) {
        lock.lock(); defer { lock.unlock() }
        compileIfNeeded(device: context.device)
        let source = context.sourceColorTexture
        let target = context.targetColorTexture
        let commandBuffer = context.commandBuffer
        let blur = state.current
        let magnitude = max(abs(blur.x), abs(blur.y), abs(blur.z))

        var params = BlurParams(velocity: SIMD2(blur.x, blur.y), zoom: blur.z,
                                samples: magnitude > 0.012 ? 16 : 10)

        if magnitude > 0.0008 {
            if target.usage.contains(.renderTarget),
               let pipeline = renderPipeline(device: context.device, format: target.pixelFormat) {
                let pass = MTLRenderPassDescriptor()
                pass.colorAttachments[0].texture = target
                pass.colorAttachments[0].loadAction = .dontCare
                pass.colorAttachments[0].storeAction = .store
                if let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass) {
                    encoder.setRenderPipelineState(pipeline)
                    encoder.setFragmentTexture(source, index: 0)
                    encoder.setFragmentBytes(&params, length: MemoryLayout<BlurParams>.stride, index: 0)
                    encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
                    encoder.endEncoding()
                    return
                }
            }
            if target.usage.contains(.shaderWrite), let pipeline = computePipeline,
               let encoder = commandBuffer.makeComputeCommandEncoder() {
                encoder.setComputePipelineState(pipeline)
                encoder.setTexture(source, index: 0)
                encoder.setTexture(target, index: 1)
                encoder.setBytes(&params, length: MemoryLayout<BlurParams>.stride, index: 0)
                let w = pipeline.threadExecutionWidth
                let h = max(1, pipeline.maxTotalThreadsPerThreadgroup / w)
                encoder.dispatchThreads(MTLSize(width: target.width, height: target.height, depth: 1),
                                        threadsPerThreadgroup: MTLSize(width: w, height: h, depth: 1))
                encoder.endEncoding()
                return
            }
        }
        // No motion: pass the frame through untouched.
        if let blit = commandBuffer.makeBlitCommandEncoder() {
            blit.copy(from: source, to: target)
            blit.endEncoding()
        }
    }
}

/// RealityView post-process effect (iOS 26+) adding subtle camera motion blur during transitions.
nonisolated struct MotionBlurEffect: PostProcessEffect {
    let renderer: MotionBlurRenderer

    mutating func prepare(for device: any MTLDevice) {
        renderer.prepare(device: device)
    }

    mutating func postProcess(context: borrowing PostProcessEffectContext<any MTLCommandBuffer>) {
        renderer.encode(context)
    }
}
