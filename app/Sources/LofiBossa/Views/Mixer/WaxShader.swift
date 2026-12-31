extension WaxRenderer {
    /// In Metal's language. `lift` is the whole idea: how far the sound pushes each point of the ball.
    static let source = """
    #include <metal_stdlib>
    using namespace metal;

    struct Scene { float4 size, ground, middle, ink; };
    struct Body { float4 place, skin, form, life, pull, wax, deep; float4 wave[12]; };

    constant bool EVERY_PIXEL [[function_constant(0)]];
    constant int LOOK [[function_constant(1)]];     // 0 wax, 1 soft clay, 2 clay shaped by hand
    constant float TAU = 6.2831853;
    constant float PHI = 1.6180340;

    static float at(constant float4 *w, int i) { i = clamp(i, 0, 47); return w[i >> 2][i & 3]; }
    // The wave at 0...1, without corners.
    static float along(constant float4 *w, float x) {
        float p = clamp(x, 0.0, 1.0) * 47.0; int i = int(p); float t = p - i;
        float a = at(w, i - 1), b = at(w, i), c = at(w, i + 1), d = at(w, i + 2);
        return b + 0.5 * t * (c - a + t * (2 * a - 5 * b + 4 * c - d + t * (3 * (b - c) + d - a)));
    }
    static float chance(float n) { return fract(sin(n * 12.9898) * 43758.5453); }

    // Smooth noise in space, -1...1.
    static float corner(int3 c) {
        uint h = uint(c.x) * 374761393u + uint(c.y) * 668265263u + uint(c.z) * 2147483647u;
        h = (h ^ (h >> 13)) * 1274126177u;
        return float((h ^ (h >> 16)) & 0xffffu) / 32767.5 - 1.0;
    }
    static float noise(float3 p) {
        int3 i = int3(floor(p)); float3 f = p - floor(p), u = f * f * (3.0 - 2.0 * f);
        #define C(x, y, z) corner(i + int3(x, y, z))
        return mix(mix(mix(C(0,0,0), C(1,0,0), u.x), mix(C(0,1,0), C(1,1,0), u.x), u.y),
                   mix(mix(C(0,0,1), C(1,0,1), u.x), mix(C(0,1,1), C(1,1,1), u.x), u.y), u.z);
        #undef C
    }

    // The nearest of `n` points spread evenly over the ball: how far, which, and its
    // height along the way the wave runs.
    constant float3 WAY = float3(0.355, 0.812, 0.457);
    static float3 nearest(float3 p, float n) {
        float turn = min(atan2(p.y, p.x), 3.14159265), up = p.z;
        float k = max(2.0, floor(log(n * 3.14159265 * sqrt(5.0) * max(1.0 - up * up, 1e-6)) / log(PHI + 1.0)));
        float f = pow(PHI, k) / sqrt(5.0);
        float2 F = float2(round(f), round(f * PHI));
        float2 kb = TAU * fract((F + 1.0) * PHI) - TAU * (PHI - 1.0), ka = -2.0 * F / n;
        float2x2 inv = float2x2(float2(ka.y, -ka.x), float2(-kb.y, kb.x)) * (1.0 / (ka.y * kb.x - ka.x * kb.y));
        float2 c = floor(inv * float2(turn, up - (1.0 - 1.0 / n)));
        float best = 8.0, which = 0.0, high = 0.0;
        for (int s = 0; s < 4; s++) {
            float i = clamp(dot(F, float2(s & 1, s >> 1) + c), 0.0, n - 1.0);
            float a = TAU * fract(i * PHI), z = 1.0 - (2.0 * i + 1.0) / n, r = sqrt(max(1.0 - z * z, 0.0));
            float3 c0 = float3(cos(a) * r, sin(a) * r, z), d = c0 - p;
            float q = dot(d, d);
            if (q < best) { best = q; which = i; high = dot(c0, WAY); }
        }
        return float3(sqrt(best), which, high);
    }

    static float3 turned(float3 p, float a, float b) {
        float c = cos(a), s = sin(a);
        p = float3(c * p.x + s * p.z, p.y, -s * p.x + c * p.z);
        c = cos(b); s = sin(b);
        return float3(p.x, c * p.y - s * p.z, s * p.y + c * p.z);
    }

    // How far out the surface is at `d`, besides the ball itself.
    static float lift(float3 d, constant Body &b) {
        float t = b.place.w, level = b.life.x, shows = b.life.y;
        float3 q = turned(d, b.pull.z, 0.5);
        // Wax is never still; clay is heavier, and slow.
        float idle = LOOK == 0 ? t : 0.4 * t;
        float h = 0.045 * (sin(2.1 * q.x + 0.9 * idle + b.pull.w) + sin(2.7 * q.y - 0.7 * idle) + sin(2.4 * q.z + 0.6 * idle + 1.7 * q.x));
        // Where the thumbs were: wide, shallow dents that stay in place on it.
        if (LOOK > 0) {
            float hand = noise(q * 2.3 + 7.0);
            h += (LOOK == 1 ? 0.022 : 0.045) * hand;
            if (LOOK == 2) {
                float3 s = nearest(q, 30.0);
                float press = 1.0 - smoothstep(0.04, 0.38, s.x);
                h -= 0.050 * press * (0.35 + 0.65 * chance(s.y + 11.0));
            }
        }
        // The wave, in rings around it.
        float ring = acos(clamp(dot(q, WAY), -1.0, 1.0)) / 3.14159265;
        h += shows * along(b.wave, ring) * (0.055 + 0.11 * level) * sin(3.14159265 * ring);
        // Folds that turn around it.
        float turn = atan2(q.z, q.x), out = length(q.xz);
        h += b.skin.w * 0.075 * out * out * sin(5.0 * turn + 3.2 * q.y + 0.5 * t);
        // Shimmer: small ripples passing over.
        h += b.form.z * 0.011 * (sin(19.0 * q.y + 3.1 * t) + sin(17.0 * (q.x + 0.6 * q.z) - 2.6 * t));
        // Spikes. Each one listens to its own bit of the wave.
        if (b.skin.x > 0.01) {
            float n = 58.0; float3 s = nearest(q, n);
            // Nothing at all where two meet: the surface runs up each one like a liquid.
            float w = min(sqrt(s.x * s.x * n + 0.012) / 1.82, 1.0), one = chance(s.y + 3.0);
            // They stand up along the wave's crests and lie down in its troughs.
            float heard = along(b.wave, acos(clamp(s.z, -1.0, 1.0)) / 3.14159265);
            float tall = b.skin.x * (0.16 + 0.52 * b.skin.y) * (0.5 + 0.35 * one + shows * (0.45 + 0.45 * level) * heard);
            tall = max(tall, 0.05 * b.skin.x) * (1.0 + 0.1 * sin(2.3 * t + 40.0 * one));
            float soft = (1.0 - w * w) * (1.0 - w * w), sharp = (1.0 - w) * (1.0 - w);
            h += tall * mix(soft, sharp, b.skin.y) - 0.13 * b.skin.x;
        }
        // Highs: fine grooves, like a record's.
        // Too fine to see on a small one, where it would only flicker.
        h += b.skin.z * 0.005 * smoothstep(20.0, 50.0, b.place.z) * sin(120.0 * ring) * smoothstep(0.04, 0.16, ring) * smoothstep(0.04, 0.16, 1.0 - ring);
        return h;
    }

    static float3 placed(float3 d, constant Body &b) {
        float3 p = d * (1.0 + lift(d, b));
        // Heavy: it gathers at the bottom. Light: at the top.
        float sag = b.form.x;
        p.xz *= 1.0 - sag * 0.24 * p.y;
        p.y = p.y * (1.0 - 0.05 * abs(sag)) - 0.05 * sag;
        p.x *= 1.0 + 0.2 * b.form.y;
        p.y *= 1.0 - 0.09 * b.form.y;
        // Pulled along, the far side comes late.
        float speed = length(b.pull.xy);
        if (speed > 0.001) {
            float2 way = b.pull.xy / speed; float s = min(speed, 1.0);
            float a = dot(p.xy, way);
            p.xy -= way * a;
            p *= 1.0 - 0.17 * s;
            p.xy += way * (a * (1.0 + 0.3 * s) - 0.4 * s * max(-a, 0.0) * max(-a, 0.0));
        }
        return p * b.life.w;
    }

    // MARK: The ground, and the waves going out over it

    struct Flat { float4 position [[position]]; };
    vertex Flat groundVertex(uint i [[vertex_id]]) {
        float2 p = float2(i == 1 ? 3 : -1, i == 2 ? 3 : -1);
        return { float4(p, 1, 1) };
    }
    fragment float4 groundFragment(Flat in [[stage_in]], constant Scene &s [[buffer(0)]], constant float4 *rings [[buffer(1)]],
                                   constant Body *bodies [[buffer(2)]], constant uint &count [[buffer(3)]]) {
        float2 p = in.position.xy / s.size.z;
        float3 c = s.ground.rgb;
        // Their shadows, thrown down and to the right: the window is at the top left.
        float shade = 0.0;
        for (uint i = 0; i < count; i++) {
            constant Body &b = bodies[i];
            float2 d = (p - b.place.xy) / b.place.z - float2(0.22, 0.34);
            shade = max(shade, b.life.z * 0.75 * (1.0 - smoothstep(0.55, 1.75, length(d * float2(1.0, 0.95)))));
        }
        float2 d = p - s.middle.xy; float far = length(d), r = s.middle.z;
        float a = abs(atan2(d.x, -d.y)) / 3.14159265;     // there and back again, so it closes
        float ink = 0.0;
        for (int k = 0; k < 6; k++) {
            float w = along(rings + 12 * k, 0.5 - 0.5 * cos(3.14159265 * a));
            float on = k == 0 ? 0.0 : k - 1 + s.size.w;     // the first is the one it wears
            if (k == 0) continue;
            float base = r * (1.5 + 0.42 * on), at = base + r * 0.17 * w * (1.0 - 0.09 * on);
            float fade = pow(1.0 - on / 5.0, 1.3) * smoothstep(0.0, 0.5, on);
            float thick = mix(1.4, 0.6, on / 5.0);
            ink = max(ink, fade * (1.0 - smoothstep(thick * 0.5, thick * 0.5 + 0.9, abs(far - at))));
        }
        c = mix(c, s.ink.rgb, ink * s.middle.w);
        // By day a shadow is thin, and has the colour of what throws it.
        float day = smoothstep(0.3, 0.8, dot(s.ground.rgb, float3(0.3, 0.6, 0.1)));
        c = mix(c * (1.0 - shade), mix(c, s.ink.rgb * 0.5, shade * 0.42), day);
        return float4(c, 1);
    }

    // MARK: The wax

    struct Point { float4 position [[position]]; float3 d; float3 n; float h; uint i [[flat]]; };

    // The slope at `d`, from three points close together.
    static float3 slope(float3 d, constant Body &b, float e) {
        float3 a = normalize(abs(d.y) < 0.9 ? cross(d, float3(0, 1, 0)) : cross(d, float3(1, 0, 0))), c = cross(d, a);
        float3 p0 = placed(d, b), p1 = placed(normalize(d + a * e), b), p2 = placed(normalize(d + c * e), b);
        float3 n = normalize(cross(p1 - p0, p2 - p0));
        return dot(n, d) < 0.0 ? -n : n;
    }

    vertex Point waxVertex(uint v [[vertex_id]], uint number [[instance_id]], constant Scene &s [[buffer(0)]],
                           const device float4 *mesh [[buffer(1)]], constant Body *bodies [[buffer(2)]],
                           constant uint &from [[buffer(3)]]) {
        uint i = from + number;
        constant Body &b = bodies[i];
        float3 d = mesh[v].xyz, p = placed(d, b);
        float2 at = b.place.xy + float2(p.x, -p.y) * b.place.z;
        Point o;
        // Each body has its own slice of the depth, the later ones in front.
        float z = (1.0 - float(i) * 0.1) - (p.z * 0.02 + 0.05);
        o.position = float4(at.x / s.size.x * 2.0 - 1.0, 1.0 - at.y / s.size.y * 2.0, clamp(z, 0.0, 0.999), 1);
        o.d = d; o.i = i; o.n = d; o.h = 0;
        if (!EVERY_PIXEL) { o.n = slope(d, b, 0.02); o.h = lift(d, b); }
        return o;
    }

    // What the wax reflects: a dark room, a window with four panes and a lamp far to the right.
    static float pane(float2 q, float2 size, float soft) {
        float2 e = size - abs(q);
        return smoothstep(-soft, soft, min(e.x, e.y));
    }
    static float3 room(float3 r, float dull, float3 wax) {
        float soft = 0.03 + 0.5 * dull;
        float3 to = normalize(float3(-0.52, 0.62, 0.6)), side = normalize(cross(float3(0, 1, 0), to)), up = cross(to, side);
        float facing = dot(r, to);
        float2 q = float2(dot(r, side), dot(r, up)) / max(facing, 0.05);
        float window = facing > 0.0 ? pane(q, float2(0.40, 0.46), soft) : 0.0;
        float bars = 1.0 - (1.0 - smoothstep(0.02, 0.02 + soft * 0.6, abs(q.x))) * 0.85 * (1.0 - dull);
        bars *= 1.0 - (1.0 - smoothstep(0.02, 0.02 + soft * 0.6, abs(q.y - 0.05))) * 0.85 * (1.0 - dull);
        float3 lamp = normalize(float3(0.85, -0.12, 0.35));
        float glow = pow(max(dot(r, lamp), 0.0), mix(46.0, 7.0, dull));
        float3 c = float3(1.0, 0.98, 0.95) * window * bars * 1.5;
        c += mix(wax, float3(1.0, 0.72, 0.45), 0.6) * glow * 0.75;
        c += wax * 0.12 * smoothstep(-0.4, 1.0, r.y);
        return c;
    }

    // Clay: no reflections. One big soft light from the top left, shadows that keep their colour, and a
    // fine dry grain.
    static float3 clay(float3 d, float3 n, float h, constant Body &b) {
        float3 q = turned(d, b.pull.z, 0.5), wax = b.wax.rgb, deep = b.deep.rgb;
        float dull = b.form.w, large = smoothstep(24.0, 60.0, b.place.z), hand = LOOK == 2 ? 1.0 : 0.0;
        // Too fine to see on a small one, where it would only flicker.
        float grain = 0.0;
        if (EVERY_PIXEL && large > 0.0) {
            float f = 46.0, e = 0.35;
            float3 p = q * f; float g = noise(p);
            float3 slant = float3(noise(p + float3(e, 0, 0)), noise(p + float3(0, e, 0)), noise(p + float3(0, 0, e))) - g;
            n = normalize(n - (0.10 + 0.10 * hand) * large * (0.7 + 0.6 * dull) * slant);
            grain = (0.6 * g + 0.4 * noise(q * 95.0)) * large;
        }
        float3 light = normalize(float3(-0.5, 0.68, 0.62));
        float facing = max(n.z, 0.0);
        float lit = smoothstep(-0.40, 1.08, dot(n, light));
        float sky = 0.5 + 0.5 * n.y;
        // The colour drifts across it, as on the characters,
        // to its neighbour: blue and pink to rose, yellow to orange, green to sea.
        float grey = dot(wax, float3(0.33));
        float drift = smoothstep(-0.5, 1.0, -0.8 * q.y + 0.5 * q.x + 0.4 * noise(q * 1.3 + 3.0));
        float most = max(wax.r, max(wax.g, wax.b));
        float3 next = wax.g >= most ? float3(0.45, 1.12, 1.43) : mix(float3(1.62, 0.92, 0.40), float3(1.32, 0.72, 0.96), smoothstep(0.35, 0.75, wax.b / most));
        wax = mix(wax, next * grey, 0.26 * drift);
        float3 pale = mix(wax, float3(1.0, 0.97, 0.93), 0.10) * 1.02;
        float3 shaded = mix(deep, max(mix(float3(grey), wax, 1.3), 0.0) * 0.36, 0.60);
        float3 col = mix(shaded, pale, lit);
        // Light from all round fills it from above, and a little comes back from below.
        col += wax * (0.03 * sky + 0.07 * (1.0 - sky) * (1.0 - lit));
        // Less gets into the hollows.
        col *= mix(0.62, 1.0, smoothstep(-0.17, 0.07, h));
        // Its dry skin catches the light at the edge.
        col += pale * 0.16 * pow(1.0 - facing, 2.5) * (0.3 + 0.7 * lit);
        // The highs polish it: from chalk to satin, never a mirror.
        float3 between = normalize(light + float3(0, 0, 1));
        col += float3(1.0, 0.98, 0.95) * pow(max(dot(n, between), 0.0), mix(26.0, 6.0, dull)) * mix(0.15, 0.015, smoothstep(0.08, 0.6, dull));
        // Shimmer: a breath of mother-of-pearl.
        float3 pearl = 0.5 + 0.5 * cos(TAU * (float3(0.0, 0.33, 0.67) + 0.7 * facing + 0.3 * n.x + 0.02 * b.place.w));
        col = mix(col, col * (0.80 + 0.45 * pearl), b.form.z * 0.5);
        return col * (1.0 + (0.035 + 0.025 * hand) * grain);
    }

    fragment float4 waxFragment(Point in [[stage_in]], constant Scene &s [[buffer(0)]], constant Body *bodies [[buffer(2)]]) {
        constant Body &b = bodies[in.i];
        float3 d = normalize(in.d);
        float3 n = EVERY_PIXEL ? slope(d, b, 0.010) : normalize(in.n);
        float h = EVERY_PIXEL ? lift(d, b) : in.h, dull = b.form.w;
        if (LOOK > 0) {
            float3 c = mix(s.ground.rgb, clay(d, n, h, b), b.life.z);
            return float4(c / (1.0 + max(max(c.r, max(c.g, c.b)) - 0.8, 0.0)), 1);
        }
        float3 wax = b.wax.rgb, deep = b.deep.rgb;
        float3 light = normalize(float3(-0.55, 0.7, 0.55));
        float facing = max(n.z, 0.0);
        // The pigment gathers in the hollows; the tips are thin and pale.
        float tip = smoothstep(-0.16, 0.22 + 0.12 * b.skin.x, h);
        float3 body = mix(mix(deep, wax, 0.35), mix(wax, float3(1), 0.12), tip);
        float lit = max(dot(n, light) * 0.62 + 0.38, 0.0);
        float hollow = mix(0.5, 1.0, smoothstep(-0.2, 0.08, h));
        float3 col = body * (0.24 + 1.06 * lit * lit) * mix(float3(1), wax * 0.6 + 0.4, 0.5) * hollow;
        // Light that went in and comes out where it is thin.
        float thin = pow(1.0 - facing, 2.2);
        col += wax * wax * thin * (0.25 + 0.8 * max(dot(n, normalize(float3(0.6, -0.5, 0.2))), 0.0));
        col += wax * tip * b.skin.x * 0.16;
        float3 r = reflect(float3(0, 0, -1), n);
        float edge = 0.045 + 0.955 * pow(1.0 - facing, 5.0);
        float3 seen = room(r, dull, wax);
        // Shimmer: the film on a puddle.
        float3 film = 0.5 + 0.5 * cos(TAU * (float3(0.0, 0.33, 0.67) + 1.1 * facing + 0.35 * n.x + 0.05 * b.place.w));
        seen = mix(seen, seen * (0.5 + film) + film * 0.10, b.form.z * 0.8);
        col += seen * mix(0.62, 0.17, dull) * (0.6 + 0.4 * hollow) + seen * edge * 0.35 * (1.0 - dull);
        col = mix(s.ground.rgb, col, b.life.z);
        // A soft shoulder, so nothing burns out.
        col = col / (1.0 + max(max(col.r, max(col.g, col.b)) - 0.8, 0.0));
        return float4(col, 1);
    }
    """
}
