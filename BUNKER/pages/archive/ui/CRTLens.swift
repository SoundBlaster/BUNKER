import AppKit
import Metal
import ZeroKitCore
import ZeroKitMac

/// The shader samples scene coordinates at a displayed pixel. AppKit needs
/// exactly the same map in points, with no second inversion or Retina factor.
@MainActor
final class CRTLens {
    var strength = 0.0 {
        didSet {
            if strength == 0 {
                scratch = nil
                applied = 0
            }
        }
    }
    private var applied: CGFloat = 0
    private var monitor: Any?

    isolated deinit {
        if let monitor { NSEvent.removeMonitor(monitor) }
    }

    func scenePoint(_ point: CGPoint, size: CGSize) -> CGPoint {
        let amount = applied
        guard amount > 0, size.width > 0, size.height > 0 else { return point }
        let x = 2 * point.x / size.width - 1
        let y = 2 * point.y / size.height - 1
        return CGPoint(x: point.x + amount * size.width * x * y * y,
                       y: point.y + amount * size.height * y * x * x)
    }

    // ZeroKit picks the hit region before dispatching actions to the page.
    // Keep window chrome, sheets and other windows in native coordinates.
    func mappedEvent(_ event: NSEvent, canvas: ZeroKitCanvasView) -> NSEvent {
        guard applied > 0, let window = canvas.window, event.window === window,
              window.attachedSheet == nil, let content = window.contentView else { return event }
        let location = event.locationInWindow
        let local = canvas.convert(location, from: nil)
        guard canvas.bounds.contains(local),
              content.hitTest(content.superview?.convert(location, from: nil) ?? location) === canvas else { return event }
        let point = canvas.convert(scenePoint(local, size: canvas.bounds.size), to: nil)
        return NSEvent.mouseEvent(with: event.type, location: point, modifierFlags: event.modifierFlags,
            timestamp: event.timestamp, windowNumber: event.windowNumber, context: nil,
            eventNumber: event.eventNumber, clickCount: event.type == .mouseMoved ? 0 : event.clickCount,
            pressure: event.type == .mouseMoved ? 0 : event.pressure) ?? event
    }

    private var pipeline: MTLComputePipelineState?
    private var scratch: MTLTexture?
    private var unavailable = false

    func install(on canvas: ZeroKitCanvasView) {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [
            .mouseMoved, .leftMouseDown, .leftMouseUp, .leftMouseDragged,
            .rightMouseDown, .rightMouseUp, .rightMouseDragged
        ]) { [weak self, weak canvas] event in
            guard let self, let canvas else { return event }
            return self.mappedEvent(event, canvas: canvas)
        }
        var hooks = canvas.renderHooks
        let phosphor = hooks.overlay
        hooks.overlay = { [weak self] pass in
            let count = phosphor?(pass) ?? 0
            guard let self, self.strength > 0 else { return count }
            return count + self.encode(pass)
        }
        canvas.renderHooks = hooks
    }

    private func encode(_ pass: CompositorPassContext) -> Int {
        applied = 0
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
        // Full scale matches 20% of the original 0.04 debug warp.
        var params = Float(strength * 0.008)
        encoder.setBytes(&params, length: MemoryLayout.size(ofValue: params), index: 0)
        let size = MTLSize(width: w, height: h, depth: 1)
        encoder.dispatchThreadgroups(MTLSize(width: (w + 15) / 16, height: (h + 7) / 8, depth: 1),
                                      threadsPerThreadgroup: MTLSize(width: 16, height: 8, depth: 1))
        encoder.endEncoding()
        guard let copy = pass.commandBuffer.makeBlitCommandEncoder() else { return 0 }
        copy.copy(from: scratch, sourceSlice: 0, sourceLevel: 0, sourceOrigin: .init(), sourceSize: size,
                  to: target, destinationSlice: 0, destinationLevel: 0, destinationOrigin: .init())
        copy.endEncoding()
        applied = CGFloat(params)
        return 2
    }

    // Pixel-space sampling keeps the center sharp and avoids bucket padding.
    private static let source = """
    #include <metal_stdlib>
    using namespace metal;
    kernel void crtLens(texture2d<float, access::sample> src [[texture(0)]],
                        texture2d<float, access::write> dst [[texture(1)]],
                        constant float &amount [[buffer(0)]],
                        uint2 id [[thread_position_in_grid]]) {
        if (id.x >= dst.get_width() || id.y >= dst.get_height()) return;
        float2 size = float2(dst.get_width(), dst.get_height());
        float2 p = float2(id) + 0.5;
        float2 q = 2.0 * p / size - 1.0;
        float2 r = q * q;
        float2 sampleAt = clamp(p + amount * size * q * r.yx, float2(0.5), size - 0.5);
        constexpr sampler s(coord::pixel, filter::linear, address::clamp_to_edge);
        float4 color = src.sample(s, sampleAt);
        dst.write(color, id);
    }
    """
}
