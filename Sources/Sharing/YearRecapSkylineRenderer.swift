import CoreVideo
import IOSurface
import Metal
import simd

/// Draws the months with a shader of its own, because SwiftUI has none before macOS 14.
final class YearRecapSkylineRenderer {
    struct Scene: Equatable {
        var place: Place
        var towers: [Tower]

        var pixels: SIMD2<Int> { SIMD2(Int(place.screen.x * place.screen.z), Int(place.screen.y * place.screen.z)) }
    }
    /// Matches `Place` in the shader.
    struct Place: Equatable {
        /// Width, height, pixels per point, seconds.
        var screen: SIMD4<Float>
        /// The colored surface: its middle and half its size.
        var surface: SIMD4<Float>
        /// The color of the card, and how much of the light in the room is on.
        var color: SIMD4<Float>
        /// Corner radius, how much the edge of the surface bends, where the water is, and how clear it is.
        var finish: SIMD4<Float>
        /// How far out of focus the months are, in points.
        var blur: Float = 0
    }
    /// Matches `Tower` in the shader.
    struct Tower: Equatable {
        /// The middle, the top, half the width, and the bottom.
        var frame: SIMD4<Float>
        /// Corner radius, how visible it is, how new it is, and how flat.
        var look: SIMD4<Float>
    }

    private static let format = MTLPixelFormat.bgra8Unorm

    private let device: MTLDevice
    private let queue: MTLCommandQueue
    private let pipeline: MTLRenderPipelineState
    private let paint: MTLTexture
    private let glow: MTLTexture

    /// Takes the colors of each month from top to bottom.
    init?(paint: [[SIMD3<Float>]]) {
        let descriptor = MTLRenderPipelineDescriptor()
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue(),
              let library = try? device.makeLibrary(source: Self.shader, options: nil)
        else { return nil }
        descriptor.vertexFunction = library.makeFunction(name: "corner")
        descriptor.fragmentFunction = library.makeFunction(name: "skyline")
        descriptor.colorAttachments[0].pixelFormat = Self.format
        guard let pipeline = try? device.makeRenderPipelineState(descriptor: descriptor), let sharp = Self.texture(paint, device),
              // Light has no edges, so it only needs a few colors of each month.
              let glow = Self.texture(paint.map { Self.averages(of: $0, 4) }, device)
        else { return nil }
        (self.device, self.queue, self.pipeline, self.paint, self.glow) = (device, queue, pipeline, sharp, glow)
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
        var place = scene.place
        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentBytes(&place, length: MemoryLayout<Place>.stride, index: 0)
        encoder.setFragmentBytes(scene.towers, length: MemoryLayout<Tower>.stride * scene.towers.count, index: 1)
        encoder.setFragmentTexture(paint, index: 0)
        encoder.setFragmentTexture(glow, index: 1)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
        commands.commit()
        commands.waitUntilCompleted()
    }

    private static func averages(of colors: [SIMD3<Float>], _ count: Int) -> [SIMD3<Float>] {
        let length = colors.count / count
        return (0..<count).map { colors[($0 * length)..<(($0 + 1) * length)].reduce(.zero, +) / Float(length) }
    }

    /// One row for each month, from top to bottom along the row.
    private static func texture(_ paint: [[SIMD3<Float>]], _ device: MTLDevice) -> MTLTexture? {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: paint[0].count, height: paint.count, mipmapped: false)
        let texture = device.makeTexture(descriptor: descriptor)
        let pixels = paint.joined().flatMap { color -> [UInt8] in
            let stored = color.clamped(lowerBound: .zero, upperBound: .one) * 255
            return [UInt8(stored.x), UInt8(stored.y), UInt8(stored.z), 255]
        }
        texture?.replace(region: MTLRegionMake2D(0, 0, paint[0].count, paint.count), mipmapLevel: 0, withBytes: pixels, bytesPerRow: paint[0].count * 4)
        return texture
    }

    private static let shader = """
    #include <metal_stdlib>
    using namespace metal;

    struct Place { float4 screen, surface, color, finish; float blur; };
    struct Tower { float4 frame, look; };
    struct Corner { float4 position [[position]]; };
    constant int months = 12;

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

    static float edge(float2 p, float2 size, float radius) {
        float2 d = abs(p) - size + radius;
        return length(max(d, 0.0)) + min(max(d.x, d.y), 0.0) - radius;
    }

    /// The months standing in front of this color.
    static float3 stand(float3 color, float2 p, float soft, constant Tower *towers, texture2d<float> paint, texture2d<float> glow, float time, float shine) {
        constexpr sampler smooth(filter::linear, address::clamp_to_edge);
        for (int i = 0; i < months; i++) {
            float4 frame = towers[i].frame, look = towers[i].look;
            float reach = frame.z * 3.2;
            float2 size = float2(frame.z, (frame.w - frame.y) * 0.5);
            float2 d = p - float2(frame.x, frame.y + size.y);
            if (look.y <= 0.0 || abs(d.x) > size.x + reach || abs(d.y) > size.y + reach) continue;
            float outside = edge(d, size, min(look.x, min(size.x, size.y)));
            if (outside > reach) continue;
            float row = (float(i) + 0.5) / float(months);

            // Its light on everything around it.
            float fall = saturate((p.y - frame.y) / (size.y * 2.0));
            float3 near = glow.sample(smooth, float2(fall, row)).rgb;
            float away = max(outside, 0.0) / reach;
            float halo = pow(1.0 - away, 3.0) * (0.12 + 0.26 * look.z) * (1.0 - look.w) * shine;
            color = mix(color, near, halo * look.y);

            float shown = smoothstep(soft, -soft, outside) * look.y;
            if (shown <= 0.0) continue;
            // Round like a drop of water: this is which way its skin faces here.
            float2 n = float2(d.x, d.y - clamp(d.y, -max(size.y - size.x, 0.0), max(size.y - size.x, 0.0))) / size.x;
            float z = sqrt(saturate(1.0 - dot(n, n)));
            // Where two colors meet, the surface climbs the glass and sways, more so while the month is rising.
            float sway = n.x * sin(time * 2.4 + float(i) * 1.7) * (0.05 + 0.22 * look.z) + (1.0 - z) * 0.30;
            float3 inside = paint.sample(smooth, float2(fall + sway * size.x / (size.y * 2.0), row)).rgb;
            float clear = 1.0 - saturate(soft / 10.0);
            float above = saturate(dot(n, float2(-0.34, -0.94)));
            float rim = pow(1.0 - z, 3.0);
            float3 body = mix(near, inside, clear) * (0.90 + 0.12 * z);
            body += inside * 0.22 * pow(saturate(n.y), 2.0);
            body += clear * rim * (0.06 + 0.62 * above);
            body += clear * 0.07 * exp(-pow((n.x + 0.30) / 0.42, 2.0)) * (1.0 - fall);
            body += look.z * 0.07 * (1.0 - fall);
            color = mix(color, mix(body, inside, look.w), shown);
        }
        return color;
    }

    fragment float4 skyline(Corner in [[stage_in]], constant Place &u [[buffer(0)]], constant Tower *towers [[buffer(1)]],
                            texture2d<float> paint [[texture(0)]], texture2d<float> glow [[texture(1)]]) {
        float scale = u.screen.z, time = u.screen.w;
        float2 p = in.position.xy / scale;

        float2 inside = p - u.surface.xy;
        float outline = edge(inside, u.surface.zw, u.finish.x);
        float shown = saturate(0.5 - outline * scale);
        if (shown <= 0.0) return 0.0;
        // The surface is thicker toward its edge and bends what is behind it.
        float2 normal = float2(edge(inside + float2(0.5, 0), u.surface.zw, u.finish.x) - edge(inside - float2(0.5, 0), u.surface.zw, u.finish.x),
                               edge(inside + float2(0, 0.5), u.surface.zw, u.finish.x) - edge(inside - float2(0, 0.5), u.surface.zw, u.finish.x));
        p -= normal * exp(outline / 18.0) * 42.0 * u.finish.y;

        // Lit from where the island is. A dark color can take more light than a pale one.
        float pale = dot(u.color.rgb, float3(0.299, 0.587, 0.114));
        float2 down = (p - float2(u.screen.x * 0.5, 0.0)) / (u.screen.xy * float2(0.62, 0.95));
        float beam = exp(-dot(down, down) * 1.4);
        float3 color = u.color.rgb * (1.0 + u.color.w * mix(0.50, 0.07, pale) * (1.5 * beam - 0.85));
        color += u.color.w * beam * (1.0 - pale) * float3(0.016, 0.024, 0.040);

        // On a pale card most colors are darker than what they would light up.
        float shine = mix(1.0, 0.4, pale);
        float pixel = 0.6 / scale + u.blur;
        float depth = p.y - u.finish.z;
        if (depth > 0.0 && u.finish.w > 0.0) {
            // The water shows the months upside down, less of them the deeper it gets.
            float deep = depth / (u.screen.y * 0.14);
            float2 mirrored = float2(p.x + sin(depth * 0.17 - time * 1.9) * 3.0 * deep, u.finish.z - depth * 1.25);
            float3 seen = stand(color, mirrored, pixel + 1.0 + 9.0 * deep, towers, paint, glow, time, shine);
            color = mix(color, seen, u.finish.w * 0.34 * pow(saturate(1.0 - deep), 1.6));
        }
        color = stand(color, p, pixel, towers, paint, glow, time, shine);
        color += noise(uint2(in.position.xy)) * 0.012 * u.color.w;
        return float4(saturate(color), 1.0) * shown;
    }
    """
}
