import CoreGraphics
import Foundation
import Metal
import simd

/// Saudade's record, made of clay: the app icon and the opening draw the same one. The icons come from
/// `tools/make_app_icon.swift`, which is built with this file, so it needs nothing else of the app.
final class ClayRecordRenderer: @unchecked Sendable {
    /// How it lies and how far its bars are out.
    struct Pose: Equatable {
        /// Radians, clockwise.
        var turn: Float = 0
        var back: Float = -0.16, aside: Float = 0.16
        var squash: Float = 0, size: Float = 1
        var bars = SIMD4<Float>(repeating: 1)
        /// 0: firm, 1: it has run down out of the picture.
        var melt: Float = 0

        /// As on the icon.
        static let resting = Pose(turn: -0.5)

        /// The opening, `t` seconds in: it flips up, settles and keeps turning; its bars come up one by one and
        /// then move as if it played.
        static func opening(at t: Double) -> Pose {
            let t = max(t, 0), lying = exp(-2.4 * t), up = 1 - lying
            var pose = Pose()
            pose.turn = Float(-0.5 + 2 * .pi / 6 * t + 5 * (1 - exp(-1.6 * t)))
            pose.back = Float(-0.16 + 1.15 * lying + 0.07 * sin(1.9 * t) * up)
            pose.aside = Float((0.16 + 0.08 * sin(1.4 * t)) * up)
            pose.squash = Float(0.28 * exp(-5 * t) * sin(13 * t))
            pose.size = Float(max(spring(t, 6.5, 0.62), 0.02))
            for bar in 0..<4 {
                let out = spring(t - 0.40 - Double(bar) * 0.11, 11, 0.45)
                let beat = 0.2 * (cos((t / 1.2 + Double(bar) * 0.25) * 2 * .pi) - 1) * min(max(t - 0.9, 0), 1)
                pose.bars[bar] = Float(max(out * (1 + beat), 0))
            }
            return pose
        }

        /// Seconds from firm to gone.
        static let meltTime = 1.25

        /// Its end, `s` seconds after it began to melt at `t`: it stops turning, sags and runs down.
        static func melting(_ s: Double, from t: Double) -> Pose {
            let way = min(max(s / meltTime, 0), 1), soft = min(way / 0.45, 1), firm = Float(1 - soft * soft * (3 - 2 * soft))
            // It coasts to a stop.
            var pose = opening(at: t + 0.4 * (1 - exp(-max(s, 0) / 0.4)))
            pose.back *= firm
            pose.aside *= firm
            pose.melt = Float(way)
            return pose
        }

        /// From 0 to 1, a little past it and back.
        private static func spring(_ t: Double, _ speed: Double, _ damping: Double) -> Double {
            t <= 0 ? 0 : 1 - exp(-damping * speed * t) * (cos(speed * t) + damping * sin(speed * t))
        }
    }

    enum Ground {
        /// Nothing but the shadow it throws.
        case clear
        case wall(SIMD3<Float>)
        /// The record alone, in greys.
        case grey
    }

    /// How much height a picture shows, in radii, so that the shadow fits too.
    static let room: Float = 3.2

    /// As the shader reads it: only groups of four, so both sides agree on the layout.
    private struct Look { var view, pose, bars, wall, more, melt: SIMD4<Float> }

    @MainActor static func shared() async -> ClayRecordRenderer? { await making.value }
    @MainActor private static let making = Task.detached(priority: .userInitiated) { () -> ClayRecordRenderer? in
        guard let device = MTLCreateSystemDefaultDevice() else { return nil }
        return try? ClayRecordRenderer(device: device)
    }

    static let pixel = MTLPixelFormat.bgra8Unorm
    let device: MTLDevice
    let queue: MTLCommandQueue
    private let pipeline: MTLRenderPipelineState

    init?(device: MTLDevice) throws {
        guard let queue = device.makeCommandQueue() else { return nil }
        self.device = device
        self.queue = queue
        let library = try device.makeLibrary(source: Self.source, options: nil)
        let d = MTLRenderPipelineDescriptor()
        d.vertexFunction = library.makeFunction(name: "recordVertex")
        d.fragmentFunction = library.makeFunction(name: "recordFragment")
        d.colorAttachments[0].pixelFormat = Self.pixel
        pipeline = try device.makeRenderPipelineState(descriptor: d)
    }

    /// The colours come multiplied with how much they cover. `room` is the height seen; `above` how much of that is
    /// above the record's middle, half of it if not given.
    func draw(_ pose: Pose, on ground: Ground = .clear, room: Float = ClayRecordRenderer.room, above: Float? = nil, rays: Int = 1,
              onto picture: MTLTexture, in buffer: MTLCommandBuffer) {
        let pass = MTLRenderPassDescriptor(), color = pass.colorAttachments[0]!
        color.texture = picture
        color.loadAction = .dontCare
        color.storeAction = .store
        guard let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        var wall = SIMD4<Float>(), grey: Float = 0
        switch ground {
        case .clear: break
        case .wall(let color): wall = SIMD4(color, 1)
        case .grey: grey = 1
        }
        var look = Look(view: SIMD4(Float(picture.width), Float(picture.height), room, grey),
                        pose: SIMD4(pose.turn, pose.back, pose.aside, pose.squash), bars: pose.bars, wall: wall,
                        more: SIMD4(pose.size, Float(rays), (above ?? room / 2) - room / 2, 0),
                        melt: SIMD4(pose.melt, room - (above ?? room / 2), 0, 0))
        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentBytes(&look, length: MemoryLayout<Look>.stride, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
    }

    /// One square picture of it.
    func still(_ pose: Pose, on ground: Ground, room: Float = ClayRecordRenderer.room, side: Int) -> CGImage? {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: Self.pixel, width: side, height: side, mipmapped: false)
        d.usage = .renderTarget
        guard let picture = device.makeTexture(descriptor: d), let bytes = device.makeBuffer(length: side * side * 4),
              let buffer = queue.makeCommandBuffer() else { return nil }
        draw(pose, on: ground, room: room, rays: 3, onto: picture, in: buffer)
        guard let copy = buffer.makeBlitCommandEncoder() else { return nil }
        copy.copy(from: picture, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(), sourceSize: MTLSize(width: side, height: side, depth: 1),
                  to: bytes, destinationOffset: 0, destinationBytesPerRow: side * 4, destinationBytesPerImage: side * side * 4)
        copy.endEncoding()
        buffer.commit()
        buffer.waitUntilCompleted()
        guard buffer.status == .completed, let space = CGColorSpace(name: CGColorSpace.sRGB),
              let data = CGDataProvider(data: Data(bytes: bytes.contents(), count: bytes.length) as CFData) else { return nil }
        let layout = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue).union(.byteOrder32Little)
        return CGImage(width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: side * 4, space: space,
                       bitmapInfo: layout, provider: data, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }

    /// In Metal's language. As the character: `record` says how far any point is from its surface, and each
    /// pixel walks along its line of sight until it is there.
    private static let source = """
    #include <metal_stdlib>
    using namespace metal;

    struct Look {
        float4 view;    // width, height in pixels; how much height is seen; 1: in greys
        float4 pose;    // turn; tipped back; turned aside; squash
        float4 bars;    // how far each is out, 0...1
        float4 wall;    // the colour of the wall behind it; 0: only the shadow on it
        float4 more;    // size; rays along each side of a pixel; how far the picture's middle is below the record's
        float4 melt;    // how far it has melted, 0...1; how far down the picture ends
    };
    enum Part { VINYL = 0, RING, LABEL, BAR, WALL };

    // MARK: Forms

    static float melt(float a, float b, float k) { float h = max(k - abs(a - b), 0.0) / k; return min(a, b) - h * h * k * 0.25; }
    static float pill(float3 p, float r, float deep, float round) {
        float2 d = float2(length(p.xy) - r + round, abs(p.z) - deep + round);
        return min(max(d.x, d.y), 0.0) + length(max(d, 0.0)) - round;
    }
    static float corner(int3 c) {
        uint h = uint(c.x) * 374761393u + uint(c.y) * 668265263u + uint(c.z) * 2147483647u;
        h = (h ^ (h >> 13)) * 1274126177u; return float((h ^ (h >> 16)) & 0xffffu) / 32767.5 - 1.0;
    }
    static float noise(float3 p) {
        int3 i = int3(floor(p)); float3 f = p - floor(p), u = f * f * (3.0 - 2.0 * f);
        #define C(x, y, z) corner(i + int3(x, y, z))
        return mix(mix(mix(C(0,0,0), C(1,0,0), u.x), mix(C(0,1,0), C(1,1,0), u.x), u.y),
                   mix(mix(C(0,0,1), C(1,0,1), u.x), mix(C(0,1,1), C(1,1,1), u.x), u.y), u.z);
        #undef C
    }
    constant float TAU = 6.2831853;
    constant float3 PLUM = float3(0.215, 0.165, 0.315);
    constant float3 TRACK[4] = { float3(0.49, 0.62, 0.92), float3(0.95, 0.77, 0.38), float3(0.93, 0.60, 0.79), float3(0.30, 0.79, 0.64) };
    constant float LONG[4] = { 0.19, 0.31, 0.145, 0.245 };
    constant float FACE = 0.13, RIM = 0.50, BACK = -0.42;      // its front, the ring's radius, the wall

    static float2 nearer(float2 a, float d, float part) { return d < a.x ? float2(d, part) : a; }
    // Melting, it sags as one soft piece and then falls. How far that is, and how much longer it has become.
    static float2 sag(constant Look &f) {
        float m = f.melt.x;
        return float2((f.melt.y + 1.3) * pow(m, 2.8), 1.0 + 0.62 * smoothstep(0.0, 0.8, m));
    }
    // From where the clay has run to, back to where it was.
    static float3 firm(float3 p, constant Look &f) {
        float m = f.melt.x;
        if (m <= 0.0) return p;
        float2 s = sag(f); float soft = smoothstep(0.0, 0.7, m), y = 1.0 - (1.0 - s.x - p.y) / s.y;
        y += 0.05 * soft * sin(3.1 * p.x + 1.0);
        // Narrower at the top, heavier at the foot.
        return float3(p.x * (1.0 + 0.20 * soft * clamp(y + 0.15, -1.2, 1.2)) + 0.03 * soft * sin(3.0 * y), y, p.z);
    }
    static float careful(constant Look &f) { return 1.0 - 0.28 * smoothstep(0.0, 0.25, f.melt.x); }

    // The drips that grow out of its lower edge, each with a round, heavier end.
    constant float3 DRIPS[5] = { float3(-0.71, 0.55, 0.115), float3(-0.40, 1.25, 0.135), float3(-0.02, 0.75, 0.125), float3(0.38, 1.55, 0.140), float3(0.70, 0.80, 0.115) };
    static float drips(float3 p, constant Look &f) {
        float2 s = sag(f); float r = 1e3, grown = smoothstep(0.10, 0.85, f.melt.x);
        for (int i = 0; i < 5; i++) {
            float3 k = DRIPS[i]; float rim = -0.80 * sqrt(1.0 - 0.75 * k.x * k.x), from = 1.0 - (1.0 - rim) * s.y - s.x, l = k.y * grown;
            float3 d = p - float3(k.x * 1.06, from, 0.02); float h = clamp(-d.y / max(l, 1e-3), 0.0, 1.0); d.y += h * l;
            r = min(r, length(d) - k.z * mix(0.80, 1.12, h * h) * smoothstep(0.05, 0.25, f.melt.x));
        }
        return r;
    }

    // From the world into the record, before it turns.
    static float3 inRecord(float3 p, constant Look &f) {
        p = firm(p, f);
        float a = f.pose.y, b = f.pose.z; p /= f.more.x;
        p = float3(p.x, p.y * cos(a) - p.z * sin(a), p.y * sin(a) + p.z * cos(a));
        p = float3(p.x * cos(b) + p.z * sin(b), p.y, p.z * cos(b) - p.x * sin(b));
        p.xy *= 1.0 - f.pose.w * 0.5; p.z *= 1.0 + f.pose.w;        // pressed flat, it gets wider
        return p;
    }
    static float2 turned(float2 p, float a) { return float2(p.x * cos(a) - p.y * sin(a), p.x * sin(a) + p.y * cos(a)); }

    static float2 record(float3 w, constant Look &f) {
        float3 p = inRecord(w, f);
        float far = pill(p, 1.06, 0.36, 0.1);
        float hanging = f.melt.x > 0.0 ? drips(w / f.more.x, f) * f.more.x : 1e3;
        if (far > 0.25) return float2(min(far * f.more.x * careful(f), hanging), VINYL);
        float2 q = turned(p.xy, f.pose.x);
        // Shaped by hand, so never quite round.
        float r = length(p.xy), uneven = 0.007 * noise(float3(q * 1.7, 3.0)), d = pill(p, 1.0 + uneven, FACE, 0.125);
        if (p.z > 0.0) {
            // Three soft furrows, pressed in with a round tool.
            float u = (r + uneven - 0.60) / 0.1167, wave = 0.5 + 0.5 * cos(TAU * u);
            d += 0.042 * wave * wave * smoothstep(-0.5, 0.0, u) * (1.0 - smoothstep(2.4, 2.9, u));
        }
        float2 s = float2(melt(d * 0.9, hanging, 0.16), VINYL);
        // A dish with a rolled rim, and the four bars lying in it. They stay upright.
        s = nearer(s, pill(p - float3(0, 0, FACE), RIM, 0.030, 0.028), LABEL);
        s = nearer(s, length(float2(r - RIM, p.z - FACE - 0.025)) - 0.066 - 0.4 * uneven, RING);
        for (int i = 0; i < 4; i++) {
            float l = max(LONG[i] * f.bars[i] - 0.058, 0.0);
            float3 b = p - float3((float(i) - 1.5) * 0.158, 0.0, FACE + 0.055); b.y -= clamp(b.y, -l, l);
            s = nearer(s, length(b) - 0.060 * smoothstep(0.0, 0.25, f.bars[i]), BAR + 0.2 * float(i));
        }
        return float2(s.x * f.more.x * 0.95 * careful(f), s.y);
    }
    static float2 shape(float3 p, constant Look &f) { return nearer(record(p, f), p.z - BACK, WALL); }

    // MARK: The clay

    static float3 paint(float3 w, float part, constant Look &f) {
        int k = int(part);
        if (k == WALL) return f.wall.rgb;
        if (k == BAR) return TRACK[int(round(fract(part) * 5.0))];
        if (k == RING) return float3(0.78, 0.70, 0.93);
        if (k == LABEL) return PLUM * 0.62;
        // Two plums rolled together: that is what shows it turning.
        float3 p = inRecord(w, f); float2 q = turned(p.xy, f.pose.x);
        return mix(float3(0.37, 0.28, 0.48), float3(0.265, 0.235, 0.455), 0.5 + 0.5 * sin(atan2(q.y, q.x) + length(q)));
    }
    static float3 slope(float3 p, constant Look &f) {
        float3 n = 0;
        for (int i = 0; i < 4; i++) { float3 s = 0.5773 * (2.0 * float3(((i + 3) >> 1) & 1, (i >> 1) & 1, i & 1) - 1.0); n += s * shape(p + s * 0.003, f).x; }
        return normalize(n);
    }
    constant float3 LIGHT = float3(-0.60, 0.56, 0.62);
    static float seen(float3 p, constant Look &f) {
        float3 way = normalize(LIGHT); float own = fract(sin(dot(floor(p * 400.0), float3(12.99, 78.23, 37.72))) * 43758.55), r = 1.0, t = 0.01 + 0.02 * own;
        for (int i = 0; i < 40; i++) {
            float d = shape(p + way * t, f).x; r = min(r, 0.5 + 0.5 * d / (0.20 * t + 0.004));
            if (r < 0.0) break; t += clamp(d * 0.7, 0.012, 0.12); if (t > 1.8) break;
        }
        r = clamp(r, 0.0, 1.0); return r * r * (3.0 - 2.0 * r);
    }
    static float hollow(float3 p, float3 n, constant Look &f) {
        float o = 0.0, w = 1.0; for (int i = 1; i <= 4; i++) { float h = 0.035 * float(i); o += w * (h - shape(p + n * h, f).x); w *= 0.65; }
        return clamp(1.0 - 2.0 * o, 0.0, 1.0);
    }
    static float3 clay(float3 p, float3 ray, float part, float pixel, constant Look &f) {
        int k = int(part); float3 n = slope(p, f), base = paint(p, part, f);
        // The marks of the hands that made it turn with it. Where a grain is smaller than a pixel it is left out.
        float3 q = inRecord(p, f); if (k == VINYL || k == RING) q.xy = turned(q.xy, f.pose.x);
        q += float(k == WALL ? 8 : k) * 3.0;
        const float e = 0.02, s = 5.2; float g = noise(q * s);
        float3 dents = float3(noise((q + float3(e, 0, 0)) * s), noise((q + float3(0, e, 0)) * s), noise((q + float3(0, 0, e)) * s)) - g;
        n = normalize(n - (k == WALL ? 0.43 : 0.87) * dents);
        float grain = noise(q * 95.0) * (1.0 - smoothstep(0.003, 0.010, pixel));

        // One big soft light from the top left, and shadows that keep their colour, as the character has.
        float3 light = normalize(LIGHT); float ao = hollow(p, n, f), sun = seen(p + n * 0.008, f);
        float lit = smoothstep(-0.44, 1.06, dot(n, light)) * mix(0.42, 1.0, sun), sky = 0.5 + 0.5 * n.y, facing = max(dot(n, -ray), 0.0);
        float3 col = mix(base * float3(0.58, 0.51, 0.65), base * 1.06 + 0.025, lit);
        col += base * (0.05 * sky + float3(0.10, 0.05, 0.05) * (1.0 - sky) * (1.0 - lit));
        col *= mix(float3(0.45, 0.39, 0.56), float3(1.0), ao);
        if (k != WALL) {
            col += mix(base, float3(1.0), 0.35) * 0.20 * pow(1.0 - facing, 3.0) * (0.35 + 0.65 * lit);
            col += 0.075 * pow(max(dot(n, normalize(light - ray)), 0.0), 10.0) * sun;
        }
        col *= 1.0 + 0.030 * grain;
        return col / (1.0 + max(max(col.r, max(col.g, col.b)) - 0.9, 0.0));
    }

    // MARK: Drawing

    struct Flat { float4 position [[position]]; };
    vertex Flat recordVertex(uint i [[vertex_id]]) { return { float4(i == 1 ? 3 : -1, i == 2 ? 3 : -1, 0, 1) }; }

    static float4 behind(float3 p, float3 ray, float2 at, float pixel, constant Look &f) {
        if (f.wall.w > 0.5) return float4(clay(p, ray, WALL, pixel, f), 1.0);
        // Only its shadow, which has run out before the picture ends.
        float there = (1.0 - smoothstep(1.0, 1.6, length(float2(at.x, at.y > 0.0 ? at.y : min(at.y + 3.0 * f.melt.x, 0.0))))) * (1.0 - smoothstep(0.1, 0.6, f.melt.x));
        if (there <= 0.0 || f.view.w > 0.5) return float4(0);
        float3 n = float3(0, 0, 1);
        return float4(0, 0, 0, 0.45 * there * (1.0 - seen(p + n * 0.008, f) * mix(0.6, 1.0, hollow(p, n, f))));
    }
    static float4 one(float2 at, float pixel, constant Look &f) {
        float3 eye = float3(0, 0, 9), ray = normalize(float3(at, 0) - eye);
        float t = 7.6, end = (BACK - eye.z) / ray.z, best = 1e3, where = t; bool hit = false;
        for (int i = 0; i < 160 && t < end; i++) {
            float d = record(eye + ray * t, f).x, wide = d / pixel;
            if (wide < best) { best = wide; where = t; }
            if (d < 0.0009) { hit = true; break; }
            t += d * 0.87;
        }
        float cover = hit ? 1.0 : clamp(1.0 - best, 0.0, 1.0); float4 sum = 0;
        if (cover < 1.0) sum = behind(eye + ray * end, ray, at, pixel, f) * (1.0 - cover);
        if (cover > 0.0) { float3 p = eye + ray * (hit ? t : where); sum += float4(clay(p, ray, record(p, f).y, pixel, f), 1.0) * cover; }
        return sum;
    }
    fragment float4 recordFragment(Flat in [[stage_in]], constant Look &f [[buffer(0)]]) {
        int n = max(int(f.more.y), 1); float pixel = f.view.z / f.view.y; float4 sum = 0;
        for (int y = 0; y < n; y++) for (int x = 0; x < n; x++) {
            float2 at = floor(in.position.xy) + (float2(x, y) + 0.5) / float(n) - 0.5 * f.view.xy;
            sum += one(float2(at.x, -at.y) * pixel + float2(0, f.more.z), pixel / float(n), f);
        }
        sum /= float(n * n);
        // The system colours the tinted icon by how bright it is.
        if (f.view.w > 0.5) sum.rgb = min(dot(sum.rgb, float3(0.3, 0.5, 0.2)) * 1.25, sum.a);
        return sum;
    }
    """
}
