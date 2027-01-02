import CoreVideo
import IOSurface
import Metal
import simd

/// A backlit landscape under the monthly curve. SwiftUI shaders need macOS 14.
final class YearRecapLandscapeRenderer {
    /// Matches Scene in the shader.
    struct Scene: Equatable {
        /// Width, height, pixels per point, seconds.
        var screen: SIMD4<Float>
        /// Left, distance between months, baseline, height.
        var plot: SIMD4<Float>
        /// Center and half size of the colored surface.
        var surface: SIMD4<Float>
        /// Corner radius and opacity.
        var edge: SIMD2<Float>
        /// Position, how far the view has pulled back, how much of the year is lit.
        var light: SIMD4<Float>

        var pixels: SIMD2<Int> { SIMD2(Int(screen.x * screen.z), Int(screen.y * screen.z)) }
    }

    private static let format = MTLPixelFormat.bgra8Unorm

    private let device: MTLDevice
    private let queue: MTLCommandQueue
    private let pipeline: MTLRenderPipelineState
    private let ridge: YearRecapRidge

    init?(ridge: YearRecapRidge) {
        guard ridge.segments(at: 0).count == 13, ridge.segments(at: 1).count == 13 else { return nil }
        self.ridge = ridge
        let descriptor = MTLRenderPipelineDescriptor()
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue(),
              let library = try? device.makeLibrary(source: Self.shader, options: nil)
        else { return nil }
        descriptor.vertexFunction = library.makeFunction(name: "corner")
        descriptor.fragmentFunction = library.makeFunction(name: "landscape")
        descriptor.colorAttachments[0].pixelFormat = Self.format
        guard let pipeline = try? device.makeRenderPipelineState(descriptor: descriptor) else { return nil }
        (self.device, self.queue, self.pipeline) = (device, queue, pipeline)
    }

    /// A picture that Metal draws and Core Animation shows, without a copy in between.
    struct Canvas {
        let size: SIMD2<Int>
        let surface: IOSurface
        let texture: MTLTexture
    }

    func canvas(_ size: SIMD2<Int>) -> Canvas? {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: Self.format, width: size.x, height: size.y, mipmapped: false)
        descriptor.usage = .renderTarget
        guard let surface = IOSurface(properties: [.width: size.x, .height: size.y, .bytesPerElement: 4,
                                                   .pixelFormat: kCVPixelFormatType_32BGRA]),
              let texture = device.makeTexture(descriptor: descriptor, iosurface: surface, plane: 0)
        else { return nil }
        if let space = CGColorSpace(name: CGColorSpace.sRGB)?.copyPropertyList() { IOSurfaceSetValue(surface, kIOSurfaceColorSpace, space) }
        return Canvas(size: size, surface: surface, texture: texture)
    }

    /// Returns once it is drawn, which takes a few milliseconds.
    func draw(_ scene: Scene, on target: MTLTexture) {
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        guard let commands = queue.makeCommandBuffer(), let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else { return }
        var uniforms = scene
        let segments = ridge.segments(at: Double(scene.light.z))
        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<Scene>.stride, index: 0)
        encoder.setFragmentBytes(segments, length: MemoryLayout<SIMD4<Float>>.stride * segments.count, index: 1)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
        commands.commit()
        commands.waitUntilCompleted()
    }

    private static let shader = """
    #include <metal_stdlib>
    using namespace metal;

    struct Scene { float4 screen, plot, surface; float2 edge; float4 light; };
    struct Corner { float4 position [[position]]; };

    vertex Corner corner(uint index [[vertex_id]]) {
        Corner out;
        out.position = float4(index == 1 ? 3 : -1, index == 2 ? 3 : -1, 0, 1);
        return out;
    }

    static float noise(uint2 p) {
        uint h = p.x * 374761393u + p.y * 668265263u;
        h = (h ^ (h >> 13)) * 1274126177u;
        h ^= h >> 16;
        h *= 2654435761u;
        h ^= h >> 15;
        return float(h & 0xffffffu) / 16777215.0 - 0.5;
    }

    fragment float4 landscape(Corner in [[stage_in]], constant Scene &u [[buffer(0)]], constant float4 *curve [[buffer(1)]]) {
        float2 p = in.position.xy / u.screen.z;
        float2 uv = p / u.screen.xy;
        float time = u.screen.w, aspect = u.screen.x / u.screen.y;
        float month = (p.x - u.plot.x) / u.plot.y + 1.0;
        float4 c = curve[clamp(int(floor(month)), 0, 12)];
        float t = saturate(month - clamp(floor(month), 0.0, 12.0));
        float value = ((c.w * t + c.z) * t + c.y) * t + c.x;
        float line = (u.plot.z - value * u.plot.w) / u.screen.y;
        float below = uv.y - line;
        float normal = max(fwidth(below), 0.00001);
        float edge = smoothstep(-normal * 0.55, normal * 0.55, below);
        float2 sun = (p - u.light.xy) / u.screen.y;
        float glow = length(sun);
        float intro = 1.0 - u.light.z;
        // Dim the sun as the view pulls back, then follow the rising edge to the end.
        float focus = smoothstep(0.5, 0.96, u.light.z);
        float rise = saturate((u.plot.z - u.light.y) / max(1.0, u.plot.w));
        float shine = focus * (0.85 + 0.40 * rise) + 1.0 - smoothstep(0.0, 0.5, u.light.z);
        float past = 1.0 - smoothstep(-0.025, 0.20, sun.x);
        float lit = mix(1.0, past, focus * (1.0 - u.light.w));
        float x = uv.x * aspect;
        float dusk = exp(-abs(below) * 7.0);
        float beam = shine * exp(-glow * mix(7.0, 3.0, intro));
        float3 gold = float3(1.0,0.39,0.16);
        float3 ice = float3(0.36,0.64,1.0);
        float3 ink = float3(0.018,0.026,0.073);
        float3 night = ink + float3(0.033,0.062,0.16) * uv.y;
        float3 sky = night;
        sky += float3(0.075,0.16,0.42) * dusk * (0.4 + 0.6 * lit);
        sky += float3(0.17,0.18,0.31) * exp(-abs(below) * 28.0) * (0.25 + 0.75 * lit);
        sky += gold * beam * 0.8 + float3(0.95,0.65,0.42) * shine * exp(-glow * 21.0);
        // Lines spread out toward the viewer, following the same horizon.
        float z = max(0.0, below) / (1.08 - line);
        float wave = 0.10 * sin(10.0*x - 0.31*time + 5.0*z) + 0.071 * cos(19.0*x + time*0.48 - 4.0*z);
        float v = z + z * (1.0 - z) * wave;
        float f = sqrt(v + 0.009) * 89.0;
        float width = max(fwidth(f), 0.001);
        float3 color = sky;
        if (edge > 0.0) {
            float stripe = 1.0 - smoothstep(0.0, min(0.5, width * 0.97), abs(fract(f + 0.5) - 0.5));
            stripe = mix(stripe, 0.25, smoothstep(0.26,0.72,width));
            float sheen = 0.5 + 0.5 * sin(8.5*x + 7.0*z + 1.7*sin(12.0*x - 4.0*z + 0.26*time) - 0.48*time);
            float3 lights = mix(ice, float3(1.0,0.58,0.33), saturate(shine * exp(-abs(sun.x)*6.0)));
            float3 body = ink + float3(0.035,0.10,0.36) * (0.26 + sheen) + ice * dusk * 0.24;
            body += lights * stripe * (0.22 + 0.64*sheen + 0.25*dusk);
            body *= (0.34 + 0.66 * lit);
            body += gold * beam * (0.32 + 0.32 * stripe);
            body = mix(body, ink, smoothstep(0.67, 0.98, uv.y) * (1.0 - 0.5*intro));
            color = mix(color, body, edge);
        }
        float rim = exp(-abs(below) / normal * 1.7);
        color += float3(0.82,0.93,1.0) * rim * (0.28 + 0.72 * lit);
        color = mix(night, color, 0.54 + 0.46 * lit);
        color += noise(uint2(in.position.xy)) * (0.039 + 0.092 * dusk * (0.5 + 0.5 * lit));
        float2 d = abs(p - u.surface.xy) - u.surface.zw + u.edge.x;
        float outline = length(max(d, 0.0)) + min(max(d.x, d.y), 0.0) - u.edge.x;
        float mask = saturate(0.5 - outline * u.screen.z);
        return float4(saturate(color), 1.0) * (mask * u.edge.y);
    }
    """
}
