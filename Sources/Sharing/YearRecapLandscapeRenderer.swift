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
        var title: YearRecapTint

        var pixels: SIMD2<Int> { SIMD2(Int(screen.x * screen.z), Int(screen.y * screen.z)) }
    }

    private static let format = MTLPixelFormat.bgra8Unorm

    private let device: MTLDevice
    private let queue: MTLCommandQueue
    private let pipeline: MTLRenderPipelineState
    private let ridge: YearRecapRidge
    private let tints: [YearRecapTint]

    init?(ridge: YearRecapRidge, tints: [YearRecapTint]) {
        guard tints.count == 12, ridge.segments(at: 0).count == 13, ridge.segments(at: 1).count == 13 else { return nil }
        self.ridge = ridge
        self.tints = tints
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
        encoder.setFragmentBytes(tints, length: MemoryLayout<YearRecapTint>.stride * tints.count, index: 2)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
        commands.commit()
        commands.waitUntilCompleted()
    }

    private static let shader = """
    #include <metal_stdlib>
    using namespace metal;

    struct Tint { float3 sky, land, sun; };
    struct Scene { float4 screen, plot, surface; float2 edge; float4 light; Tint title; };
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

    static Tint shade(constant Tint *months, float month) {
        float m = clamp(month, 0.0, 11.0);
        int i = min(int(m), 10);
        float t = smoothstep(0.0, 1.0, m - float(i));
        return Tint{mix(months[i].sky, months[i+1].sky, t), mix(months[i].land, months[i+1].land, t),
                    mix(months[i].sun, months[i+1].sun, t)};
    }

    fragment float4 landscape(Corner in [[stage_in]], constant Scene &u [[buffer(0)]],
                              constant float4 *curve [[buffer(1)]], constant Tint *months [[buffer(2)]]) {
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
        // The light spreads further across neighboring months away from the edge.
        float spread = 1.25 - 0.73 * dusk;
        Tint local = shade(months, month - 1.0);
        Tint left = shade(months, month - 1.0 - spread);
        Tint right = shade(months, month - 1.0 + spread);
        float3 sunColor = shade(months, (u.light.x - u.plot.x) / u.plot.y).sun;
        float3 light = local.land * 0.50 + (left.land + right.land) * 0.25;
        float3 halo = local.sky * 0.50 + (left.sky + right.sky) * 0.25;
        // Trade the title light for the provider palette while the sun dips during the pullback.
        float reveal = smoothstep(0.12, 0.88, u.light.z);
        sunColor = mix(u.title.sun, sunColor, reveal);
        light = mix(u.title.land, light, reveal);
        halo = mix(u.title.sky, halo, reveal);
        float3 shadow = light * light * light * light;
        float3 ink = float3(0.018,0.023,0.050);
        float3 night = ink + float3(0.026,0.034,0.073) * uv.y;
        float3 sky = night;
        sky += mix(halo * halo, shadow, 0.45) * 0.42 * dusk * (0.32 + 0.68 * lit);
        sky += light * 0.32 * exp(-abs(below) * 23.0) * (0.25 + 0.75 * lit);
        sky += sunColor * sunColor * beam * 0.81 + mix(sunColor, float3(1.0), 0.40) * shine * exp(-glow * 21.0);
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
            float3 lights = mix(light, sunColor, saturate(shine * exp(-abs(sun.x)*6.0)) * 0.72);
            float3 body = ink + shadow * 0.34 * (0.26 + sheen) + light * dusk * 0.24;
            body += lights * stripe * (0.22 + 0.64*sheen + 0.25*dusk);
            body *= (0.34 + 0.66 * lit);
            body += sunColor * beam * (0.32 + 0.32 * stripe);
            // Let the contours fall into shadow behind the calendar.
            float fade = smoothstep(mix(0.60, 0.67, intro), mix(0.77, 0.98, intro), uv.y);
            body = mix(body, ink, fade * (1.0 - 0.5*intro));
            color = mix(color, body, edge);
        }
        float rim = exp(-abs(below) / normal * 1.7);
        color += mix(light, float3(1.0), 0.72) * rim * (0.28 + 0.72 * lit);
        color = mix(night, color, 0.54 + 0.46 * lit);
        color += noise(uint2(in.position.xy)) * (0.039 + 0.092 * dusk * (0.5 + 0.5 * lit));
        float2 d = abs(p - u.surface.xy) - u.surface.zw + u.edge.x;
        float outline = length(max(d, 0.0)) + min(max(d.x, d.y), 0.0) - u.edge.x;
        float mask = saturate(0.5 - outline * u.screen.z);
        return float4(saturate(color), 1.0) * (mask * u.edge.y);
    }
    """
}
