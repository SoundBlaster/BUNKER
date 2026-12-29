import Foundation
import Metal
import ZeroKitCore
import ZeroKitMac

/// Final pass on the archive surface. Keep the native input and accessibility
/// coordinate space within one point in production. Debug can exaggerate the warp.
@MainActor
final class CRTLens {
    private var strength = 0.0
    private var extraCurve = 0.0
    private var active: Bool { strength > 0 || extraCurve > 0 }

    func configure(_ effects: DisplayEffects) {
        strength = effects.lens
        #if DEBUG
        extraCurve = effects.debugCurve
        #endif
        if !active { scratch = nil }
    }
    private var pipeline: MTLComputePipelineState?
    private var scratch: MTLTexture?
    private var unavailable = false

    func install(on canvas: ZeroKitCanvasView) {
        var hooks = canvas.renderHooks
        let phosphor = hooks.overlay
        hooks.overlay = { [weak self] pass in
            let count = phosphor?(pass) ?? 0
            guard let self, self.active else { return count }
            return count + self.encode(pass)
        }
        canvas.renderHooks = hooks
    }

    private func encode(_ pass: CompositorPassContext) -> Int {
        let target = pass.targetTexture
        let device = target.device
        guard !unavailable, target.sampleCount == 1 else { return 0 }
        if pipeline == nil {
            do {
                let library = try device.makeLibrary(source: Self.source, options: nil)
                guard let function = library.makeFunction(name: "crtLens") else { return 0 }
                pipeline = try device.makeComputePipelineState(function: function)
            } catch {
                unavailable = true
                NSLog("CRT lens unavailable: %@", String(describing: error))
                return 0
            }
        }
        let w = min(pass.viewportPx.x, target.width)
        let h = min(pass.viewportPx.y, target.height)
        guard let pipeline, w > 0, h > 0 else { return 0 }
        if scratch?.width != w || scratch?.height != h || scratch?.pixelFormat != target.pixelFormat {
            let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: target.pixelFormat,
                width: w, height: h, mipmapped: false)
            desc.storageMode = .private
            desc.usage = .shaderWrite
            scratch = device.makeTexture(descriptor: desc)
        }
        guard let scratch, let encoder = pass.commandBuffer.makeComputeCommandEncoder() else { return 0 }
        encoder.label = "BUNKER CRT lens"
        encoder.setComputePipelineState(pipeline)
        encoder.setTexture(target, index: 0)
        encoder.setTexture(scratch, index: 1)
        var params = SIMD4<Float>(pass.scale, Float(strength), Float(extraCurve), 0)
        encoder.setBytes(&params, length: MemoryLayout.size(ofValue: params), index: 0)
        let size = MTLSize(width: w, height: h, depth: 1)
        encoder.dispatchThreadgroups(MTLSize(width: (w + 15) / 16, height: (h + 7) / 8, depth: 1),
                                      threadsPerThreadgroup: MTLSize(width: 16, height: 8, depth: 1))
        encoder.endEncoding()
        guard let copy = pass.commandBuffer.makeBlitCommandEncoder() else { return 0 }
        copy.copy(from: scratch, sourceSlice: 0, sourceLevel: 0, sourceOrigin: .init(), sourceSize: size,
                  to: target, destinationSlice: 0, destinationLevel: 0, destinationOrigin: .init())
        copy.endEncoding()
        return 2
    }

    // Pixel-space sampling keeps the center sharp and avoids bucket padding.
    // Only the two non-interactive rails get extra bow, inside their gutters.
    #if DEBUG
    // Maximum displacement at the corner is 4% of each viewport dimension.
    private static let debugWarp = "delta += 0.04 * params.z * size * q * r.yx;"
    #else
    private static let debugWarp = ""
    #endif
    private static let source = """
    #include <metal_stdlib>
    using namespace metal;
    kernel void crtLens(texture2d<float, access::sample> src [[texture(0)]],
                        texture2d<float, access::write> dst [[texture(1)]],
                        constant float4 &params [[buffer(0)]],
                        uint2 id [[thread_position_in_grid]]) {
        if (id.x >= dst.get_width() || id.y >= dst.get_height()) return;
        float2 size = float2(dst.get_width(), dst.get_height());
        float2 p = float2(id) + 0.5;
        float2 q = 2.0 * p / size - 1.0;
        float2 r = q * q;
        float2 offset = 0.68 * q * r.yx * r.yx;
        float top = p.y / params.x;
        float bottom = (size.y - p.y) / params.x;
        float upperRail = 1.0 - smoothstep(4.0, 12.0, abs(top - 49.5));
        float lowerRail = 1.0 - smoothstep(2.5, 5.5, abs(bottom - 11.5));
        offset.y += r.x * (1.6 * lowerRail - 3.0 * upperRail);
        float2 delta = offset * params.x * params.y;
        \(debugWarp)
        float2 sampleAt = clamp(p + delta, float2(0.5), size - 0.5);
        constexpr sampler s(coord::pixel, filter::linear, address::clamp_to_edge);
        float4 color = src.sample(s, sampleAt);
        color.rgb *= 1.0 - 0.12 * params.y * r.x * r.y;
        dst.write(color, id);
    }
    """
}
