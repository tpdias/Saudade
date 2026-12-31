extension ClayCharacterRenderer {
    /// In Metal's language. The character is not made of triangles: `shape` says how far any point is
    /// from its surface, and each pixel walks along its line of sight until it is there. That is what
    /// lets the parts melt into each other like clay, in every pose.
    static let source = """
    #include <metal_stdlib>
    using namespace metal;

    struct Figure {
        float4 view;            // width, height in pixels; how much height is seen; the height of the middle
        float4 look;            // body shown, notes shown, time, rays along each side of a pixel
        float4 headX, headY, headZ, headAt;     // the way from the world into the head; where it is; squash
        float4 face;            // eyes, joy, -, smile
        float4 more;            // gaze x, y; mouth; beat
        float4 body;            // lean, shrug, lift; the highest it reaches
        float4 shoulder[2], elbow[2], wrist[2];
        float4 handX[2], handY[2], handZ[2];
        float4 camera;          // how far away; how much higher than what it looks at; where to begin and to end
        float4 props;           // the desk shown; the records' turns, left and right; the fader
        float4 book;            // the middle of its spine; how much the plant sways
        float4 pencil[2];       // its point and its end; how thick
    };

    enum Part { SKIN = 0, HAIR, BAND, CUSHION, SHELL, INK, MOUTH, SHIRT, SLEEVE, HAND, NECK,
                TABLE, DECK, VINYL, LABEL, KNOB, STEM, SHADE, LEAF, POT, SOIL, COVER, PAGE, PENCIL };

    // MARK: Forms

    static float melt(float a, float b, float k) { float h = max(k - abs(a - b), 0.0) / k; return min(a, b) - h * h * k * 0.25; }
    static float carve(float a, float b, float k) { return -melt(-a, -b, k); }
    static float egg(float3 p, float3 r) { float a = length(p / r), b = length(p / (r * r)); return a * (a - 1.0) / max(b, 1e-4); }
    static float roll(float3 p, float3 a, float3 b, float ra, float rb) {
        float3 pa = p - a, ba = b - a;
        float h = clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0);
        return length(pa - ba * h) - mix(ra, rb, h * h * (3.0 - 2.0 * h));
    }
    // A pill box lying along x.
    static float disc(float3 p, float r, float deep, float round) {
        float2 d = float2(length(p.yz) - r + round, abs(p.x) - deep + round);
        return min(max(d.x, d.y), 0.0) + length(max(d, 0.0)) - round;
    }
    // A little roll of clay laid on the face: a piece of a circle, `bend` high and `w` to each side.
    static float bow(float2 p, float w, float bend) {
        p.x = abs(p.x);
        if (abs(bend) < 0.004) return length(float2(max(p.x - w, 0.0), p.y));
        p.y = bend < 0.0 ? -p.y : p.y; bend = min(abs(bend), w * 0.98);
        float r = (w * w + bend * bend) / (2.0 * bend), ends = r - bend;
        p.y += ends + 0.5 * bend;       // from the middle of the circle
        return p.x * ends < w * p.y ? abs(length(p) - r) : length(p - float2(w, ends));
    }

    // MARK: The head. Its ball is at 0 with the radius 1, drawn up a little.

    constant float TALL = 0.45;
    // How far up its straight part, without a corner where the round begins.
    static float up(float y) { return 0.5 * (TALL + sqrt(y * y + 0.02) - sqrt((y - TALL) * (y - TALL) + 0.02)); }
    static float3 ball(float3 q) { return float3(q.x, q.y - up(q.y), q.z); }
    static float front(float2 p) { float y = p.y - up(p.y); return sqrt(max(1.0 - p.x * p.x - y * y, 0.0)); }

    static float hairline(float3 q) {
        float x = q.x, side = abs(x + 0.02);
        float line = 0.80 + 0.045 * cos(5.4 * x + 1.9) - 0.52 * smoothstep(0.52, 1.04, side);
        return mix(-0.42, line, smoothstep(-0.25, 0.25, q.z));
    }

    static float2 nearer(float2 a, float d, float part) { return d < a.x ? float2(d, part) : a; }

    static float2 head(float3 q, constant Figure &f) {
        float2 r = float2(length(ball(q)) - 1.0, SKIN);
        // The nose, grown out of the face.
        float3 n = q - float3(0.0, -0.01, 1.01);
        n.x *= 1.0 + 1.1 * clamp(n.y, -0.1, 0.2);
        r.x = melt(r.x, egg(n, float3(0.100, 0.130, 0.120)), 0.03);

        // The hair: a thick cap with a soft lip.
        float cap = length(ball(q)) - 1.085;
        r = nearer(r, carve(cap, (hairline(q) - q.y) * 0.72, 0.21), HAIR);

        // The headphones.
        float3 b = q - float3(0.0, 0.42, 0.0);
        float bow1 = b.y > 0.0 ? length(float2(length(b.xy) - 1.27, b.z)) : length(float3(abs(b.x) - 1.27, b.y, b.z));
        r = nearer(r, bow1 - 0.130, BAND);
        float3 c = float3(abs(q.x), q.y - 0.12, q.z);
        r = nearer(r, disc(c - float3(1.13, 0.0, 0.0), 0.64, 0.255, 0.235), CUSHION);
        r = nearer(r, disc(c - float3(1.40, 0.0, 0.0), 0.48, 0.225, 0.205), SHELL);

        // The face: rolls and beads laid onto the front.
        if (q.z > 0.3 && r.x < 0.35) {
            float open = f.face.x, joy = f.face.y, deep = q.z - front(q.xy);
            float3 e = float3(abs(q.x) - 0.385, q.y - 0.15, deep);
            float2 gaze = f.more.xy;
            float own = q.x < 0.0 ? 1.0 : -1.0;     // both look the same way
            float2 look = float2(-own * gaze.x, gaze.y);
            float2 at = e.xy - look * float2(0.035, 0.05) * open;
            // Shut, a bow; open, the bow draws together into a bead.
            float lid = bow(float2(at.x, at.y * mix(1.0, 0.84, open)), mix(0.142, 0.008, open), 0.105 * joy * (1.0 - open) * (1.0 - open));
            float thick = mix(0.030, 0.076, open * open);
            r = nearer(r, length(float2(lid, deep)) - thick, INK);

            // The mouth: a bow too; singing, it opens into a half moon.
            float2 m = float2(q.x, q.y + 0.31);
            float sing = f.more.z, lips = length(float2(bow(m, 0.185, -0.095 * f.face.w), deep)) - 0.028;
            if (sing > 0.01) {
                float3 o = float3(m.x, m.y - 0.02, deep);
                float moon = carve(egg(o, float3(0.17 + 0.02 * f.face.w, 0.05 + 0.20 * sing, 0.045)), (o.y - 0.045) * 0.9, 0.05);
                lips = mix(lips, moon, smoothstep(0.0, 0.30, sing));
            }
            r = nearer(r, lips, MOUTH);
        }
        return r;
    }

    // MARK: The body

    // Details too small for the picture's pixels are left out, or they would flicker.
    static float fine(constant Figure &f) { return 1.0 - smoothstep(0.014, 0.034, f.view.z / f.view.y); }
    // Little rolls side by side around an axis, like ribbing.
    static float ribs(float turn, float number) { float s = sin(0.5 * number * turn); return sqrt(s * s + 0.05) - 0.65; }

    constant float HAND_SIZE = 1.14;
    // x across the palm towards the thumb, y along the fingers, z out of its back.
    static float3 inHand(float3 p, constant Figure &f, int i) {
        float3 d = p - f.wrist[i].xyz;
        return float3(dot(d, f.handX[i].xyz), dot(d, f.handY[i].xyz), dot(d, f.handZ[i].xyz)) / HAND_SIZE;
    }

    // Simple and smooth: a soft palm, four round fingers that bend, and a thumb.
    static float hand(float3 p, constant Figure &f, int i) {
        float far = length(p - f.wrist[i].xyz - 0.33 * f.handY[i].xyz) - 0.60;
        if (far > 0.30) return far;
        float3 h = inHand(p, f, i);
        float curl = f.handX[i].w;
        float r = egg(h - float3(0.0, 0.20, 0.0), float3(0.240, 0.235, 0.165));
        r = melt(r, roll(h, float3(0.0, -0.12, 0.0), float3(0.0, 0.12, 0.0), 0.145, 0.15), 0.08);
        const float LONG[4] = { 0.20, 0.25, 0.27, 0.24 };
        for (int k = 0; k < 4; k++) {
            // The outer ones bend a little more, so they never move as one piece.
            float s = float(k) - 1.5, l = LONG[k], own = curl * (1.12 - 0.08 * float(k)), a = 0.8 * own, b = 1.9 * own;
            float3 from = float3(s * 0.122, 0.32 - 0.016 * s * s, 0.0);
            float3 mid = from + 0.5 * l * normalize(float3(s * 0.24, cos(a), -sin(a))), tip = mid + 0.5 * l * normalize(float3(s * 0.20, cos(b), -sin(b)));
            r = melt(r, melt(roll(h, from, mid, 0.077, 0.078), roll(h, mid, tip, 0.078, 0.077), 0.05), 0.030);
        }
        float t = 0.5 * curl;
        float3 bend = float3(0.290 - 0.04 * t, 0.165, -0.03 - 0.06 * t), end = bend + float3(0.085 - 0.09 * t, 0.115, -0.02 - 0.08 * t);
        r = melt(r, melt(roll(h, float3(0.12, 0.06, -0.01), bend, 0.090, 0.086), roll(h, bend, end, 0.086, 0.082), 0.05), 0.07);
        return r * HAND_SIZE * 0.92;
    }

    // A part's number carries what it is made of after the point: 0.25 for the right side, 0.1 for its trimming.
    static float2 sleeve(float3 p, constant Figure &f, int i) {
        float3 a = f.shoulder[i].xyz, b = f.elbow[i].xyz, w = f.wrist[i].xyz;
        float part = SLEEVE + 0.25 * float(i);
        float arm = melt(roll(p, a, b, 0.50, 0.55), roll(p, b, w, 0.55, 0.43), 0.34);
        if (arm > 0.4) return float2(arm - 0.05, part);
        float3 way = normalize(w - b), d = p - w;
        float along = dot(d, way); float3 o = d - way * along;
        float3 u = normalize(cross(way, float3(0.2, 0.3, 1.0)));
        float turn = atan2(dot(o, u), dot(o, cross(way, u))), wide = length(o), sharp = fine(f);
        // It gathers above the cuff: uneven folds that run around it, and a few more in the bend of the elbow.
        float gathered = smoothstep(-0.95, -0.40, along) * (1.0 - smoothstep(-0.27, -0.20, along));
        arm += 0.014 * gathered * sin(27.0 * along + 1.5 * sin(2.0 * turn + 1.3 * float(i)) + 0.8 * sin(3.0 * turn));
        float3 inner = p - b - normalize(normalize(a - b) + normalize(w - b)) * 0.42;
        arm += 0.010 * (1.0 - smoothstep(0.10, 0.45, length(inner))) * sin(24.0 * dot(inner, normalize(w - a)));
        arm = carve(arm, along + 0.21, 0.22) * 0.86;
        // The cuff: a band of ribs, rounded at both ends.
        float2 k = float2(abs(wide - 0.262), abs(along + 0.085) - 0.075);
        float cuff = length(max(k, 0.0)) + min(max(k.x, k.y), 0.0) - 0.100;
        cuff = (cuff - 0.024 * sharp * ribs(turn, 16.0)) * 0.78;
        return cuff < arm ? float2(cuff, part + 0.1) : float2(arm, part);
    }

    static float2 torso(float3 p, constant Figure &f) {
        float3 top = float3(0.0, -1.62 + 0.5 * f.body.y + f.body.z, 0.0);
        float lean = f.body.x, sharp = fine(f);
        float3 s = p; s.x -= lean * (p.y + 4.4) * 0.6;
        float2 r = float2(roll(p, float3(f.headAt.xy + float2(0.0, -0.75), f.headAt.z - 0.05), float3(lean * 1.2, -1.60, -0.05), 0.33, 0.36), NECK);
        float3 q = s - top; q.z /= 0.86;
        float shirt = roll(q, float3(0.0, -0.52, 0.0), float3(0.0, -2.0, 0.0), 0.86, 1.10);
        if (shirt < 0.25) {
        // Soft folds: pulled from under the arms, and hanging from the collar.
        float flank = smoothstep(0.35, 0.80, abs(q.x)) * smoothstep(-0.55, -0.85, q.y);
        shirt += 0.009 * flank * sin(12.0 * q.y - 7.0 * abs(q.x) + 1.2 * sin(3.0 * q.y));
        float round = atan2(q.x, q.z + 0.05), out = length(q.xz);
        shirt += 0.007 * smoothstep(0.42, 0.55, out) * (1.0 - smoothstep(0.62, 0.95, out)) * smoothstep(-0.75, -0.1, q.y) * sin(9.0 * round + 1.0);
        }
        r = nearer(r, shirt * 0.86, SHIRT);
        // The collar: two rolls of ribs, folded over.
        float3 c = s - top - float3(0.0, 0.245, -0.05);
        float wide = length(c.xz);
        if (abs(c.y) < 0.5 && wide < 0.9) {
            float rib = 0.022 * sharp * ribs(atan2(c.x, c.z), 24.0);
            float2 k = float2(abs(wide - 0.415 + 0.10 * c.y), abs(c.y) - 0.065);
            float band = length(max(k, 0.0)) + min(max(k.x, k.y), 0.0) - 0.102;
            float lip = length(float2(wide - 0.385, c.y - 0.140)) - 0.075;
            r = nearer(r, (min(band, lip) - rib) * 0.80, SHIRT + 0.1);
        }
        for (int i = 0; i < 2; i++) {
            float2 arm = sleeve(p, f, i);
            // Pressed together softly where they meet.
            r = float2(melt(arm.x, r.x, 0.07), arm.x < r.x ? arm.y : r.y);
            r = nearer(r, hand(p, f, i), HAND + 0.25 * float(i));
        }
        return r;
    }

    // MARK: What it has around it

    static float box(float3 p, float3 b, float r) { float3 d = abs(p) - b + r; return length(max(d, 0.0)) + min(max(d.x, max(d.y, d.z)), 0.0) - r; }
    // Standing on the table: a round thing that gets wider or narrower on its way up.
    static float pot(float3 p, float low, float high, float ra, float rb, float k) {
        float h = clamp((p.y - low) / (high - low), 0.0, 1.0), wide = length(p.xz);
        return carve((wide - mix(ra, rb, h)) * 0.95, abs(p.y - 0.5 * (low + high)) - 0.5 * (high - low), k);
    }
    static float leaf(float3 p, float3 way, float tall, float wide, float sway) {
        float c = cos(sway), s = sin(sway);
        way = normalize(float3(way.x * c + way.y * s, way.y * c - way.x * s, way.z));
        float3 side = normalize(cross(way, float3(0.0, 0.25, 1.0))), face = cross(side, way);
        float3 q = float3(dot(p, side), dot(p, way), dot(p, face));
        float along = clamp(q.y / tall, 0.0, 1.0);
        // It bows a little, is fullest above the middle, and has a fold along the middle.
        q.z += 0.16 * along * along * tall;
        q.x /= 0.72 + 0.42 * sin(3.14159 * pow(along, 1.25));
        float d = egg(q - float3(0.0, 0.5 * tall, 0.0), float3(wide, 0.54 * tall, 0.085));
        return (d + 0.020 * exp(-pow(q.x / 0.028, 2.0)) * smoothstep(1.0, 0.8, along)) * 0.72;
    }

    constant float TOP = -3.55;         // of the table
    constant float2 RECORD = float2(1.07, 2.04);
    constant float3 LAMP = float3(-2.86, TOP, 1.9), PLANT = float3(2.84, TOP, 1.9);
    constant float4 LEAVES[5] = { float4(-0.40, 1.0, -0.05, 1.42), float4(0.58, 0.95, -0.05, 1.22), float4(-0.95, 0.50, 0.35, 0.86),
                                  float4(0.10, 0.80, 0.42, 0.98), float4(0.98, 0.42, 0.30, 0.74) };

    static float2 desk(float3 p, constant Figure &f) {
        float above = p.y + 1.0;            // the lamp is the highest
        if (above > 0.30) return float2(above, TABLE);
        float2 r = float2(box(p - float3(0.0, TOP - 0.62, 2.1), float3(3.62, 0.62, 1.05), 0.24), TABLE);

        // The deck, with two records.
        float near = box(p - float3(0.0, TOP + 0.24, 2.04), float3(2.0, 0.30, 0.96), 0.05);
        if (near > 0.30) r = nearer(r, near, DECK);
        else {
            r = nearer(r, box(p - float3(0.0, TOP + 0.17, 2.04), float3(1.96, 0.20, 0.92), 0.15), DECK);
            float3 d = float3(abs(p.x) - RECORD.x, p.y - (TOP + 0.385), p.z - RECORD.y);
            r = nearer(r, disc(d.yxz, 0.74, 0.045, 0.042), VINYL);
            r = nearer(r, disc(d.yxz - float3(0.035, 0, 0), 0.25, 0.028, 0.026), LABEL);
            r = nearer(r, length(d - float3(0.0, 0.065, 0.0)) - 0.035, KNOB);
            // Knobs, the fader between the records, and a row of buttons.
            float3 k = p - float3(-0.13, TOP + 0.40, 1.62);
            r = nearer(r, roll(k, float3(0), float3(0, 0.09, 0), 0.075, 0.065), KNOB + 0.2);
            r = nearer(r, roll(k - float3(0.26, 0, 0), float3(0), float3(0, 0.09, 0), 0.075, 0.065), KNOB + 0.4);
            r = nearer(r, box(p - float3(0.17 * f.props.w, TOP + 0.43, 2.10), float3(0.065, 0.085, 0.12), 0.05), KNOB + 0.6);
            float x = clamp(round(p.x / 0.20), -1.0, 1.0);
            r = nearer(r, egg(p - float3(0.20 * x, TOP + 0.375, 2.62), float3(0.066, 0.050, 0.066)), KNOB + 0.5 + 0.2 * x);
        }

        // The lamp.
        float3 l = p - LAMP;
        near = length(l.xz) - 0.86;
        if (near > 0.30) r = nearer(r, near, STEM);
        else {
            r = nearer(r, disc((l - float3(0, 0.075, 0)).yxz, 0.50, 0.085, 0.08), STEM);
            r = nearer(r, roll(l, float3(0, 0.1, 0), float3(0, 1.6, 0), 0.085, 0.080), STEM);
            r = nearer(r, pot(l, 1.30, 2.26, 0.71, 0.47, 0.20), SHADE);
        }

        // The plant.
        l = p - PLANT;
        near = length(l - float3(0, 0.95, 0)) - 1.45;
        if (near > 0.30) r = nearer(r, near, LEAF);
        else {
            float pots = min(pot(l, 0.0, 0.60, 0.40, 0.50, 0.12), length(float2(length(l.xz) - 0.465, l.y - 0.56)) - 0.085);
            r = nearer(r, pots, POT);
            r = nearer(r, disc((l - float3(0, 0.585, 0)).yxz, 0.44, 0.03, 0.02), SOIL);
            for (int i = 0; i < 5; i++) {
                float own = f.book.w * (0.8 + 0.25 * float(i));
                r = nearer(r, leaf(l - float3(0.0, 0.52, 0.0), LEAVES[i].xyz, LEAVES[i].w, 0.225, own), LEAF + 0.15 * float(i));
            }
        }
        return r;
    }

    // The way a book is held to read in it: x along the lines, y up the page, z out of the page.
    static float3 inBook(float3 p, constant Figure &f) {
        float3 d = p - f.book.xyz;
        return float3(d.x, 0.80 * d.y + 0.60 * d.z, 0.60 * d.y - 0.80 * d.z);
    }
    static float2 writing(float3 p, constant Figure &f) {
        float3 b = inBook(p, f);
        float far = length(b) - 1.45;
        float2 r = float2(far, COVER);
        if (far < 0.30) {
            float x = abs(b.x), c = 0.94, s = 0.34;
            float3 e = float3(x * c + b.z * s, b.y, b.z * c - x * s);
            r = float2(box(e - float3(0.56, 0.0, 0.0), float3(0.58, 0.70, 0.060), 0.058), COVER);
            r.x = melt(r.x, roll(b, float3(0, -0.62, 0.01), float3(0, 0.62, 0.01), 0.075, 0.075), 0.05);
            // The pages swell towards the middle.
            r = nearer(r, box(e - float3(0.54, 0.0, 0.095 + 0.03 * sin(2.6 * e.x)), float3(0.50, 0.64, 0.060), 0.05) * 0.9, PAGE);
        }
        float3 a = f.pencil[0].xyz, z = f.pencil[1].xyz, d = p - a, way = normalize(z - a);
        float along = clamp(dot(d, way), 0.0, length(z - a));
        return nearer(r, length(d - way * along) - f.pencil[1].w * (0.25 + 0.75 * smoothstep(0.0, 0.20, along)), PENCIL);
    }

    static float3 inHead(float3 p, constant Figure &f) {
        float3 d = p - f.headAt.xyz;
        float3 q = float3(dot(f.headX.xyz, d), dot(f.headY.xyz, d), dot(f.headZ.xyz, d));
        float s = f.headAt.w;       // pressed flat, it gets wider
        q.y = (q.y + 1.0) * (1.0 + s) - 1.0;
        q.xz *= 1.0 - 0.5 * s;
        return q;
    }

    static float2 nearest2(float2 a, float2 b) { return a.x < b.x ? a : b; }
    static float2 shape(float3 p, constant Figure &f) {
        float2 r = float2(1e3, SKIN);
        float3 q = inHead(p, f);
        float far = length(q - float3(0, 0.25, 0)) - 1.75;     // nothing of the head is outside of this
        r = far > 0.3 ? float2(far, SKIN) : head(q, f);
        // Nothing of the body is above this height.
        float above = p.y - f.body.w;
        if (f.look.x > 0.5 && above > 0.30) r.x = min(r.x, above);
        else if (f.look.x > 0.5) { float2 b = torso(p, f); if (b.x < r.x) r = b; }
        if (f.props.x > 0.5) r = nearest2(r, desk(p, f));
        else if (f.pencil[1].w > 0.001) r = nearest2(r, writing(p, f));
        return r;
    }

    static float3 slope(float3 p, constant Figure &f) {
        float3 n = 0; const float e = 0.004;
        for (int i = 0; i < 4; i++) {
            float3 s = 0.5773 * (2.0 * float3(((i + 3) >> 1) & 1, (i >> 1) & 1, i & 1) - 1.0);
            n += s * shape(p + s * e, f).x;
        }
        return normalize(n);
    }

    // MARK: The clay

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

    constant float3 BLUE = float3(0.58, 0.65, 0.81), LILAC = float3(0.80, 0.70, 0.81), VIOLET = float3(0.60, 0.51, 0.73),
                    ROSE = float3(0.88, 0.68, 0.76), CORAL = float3(0.90, 0.56, 0.54), MINT = float3(0.58, 0.79, 0.73),
                    CREAM = float3(0.87, 0.785, 0.71);

    // The colours run into each other across each part, as they were rolled together.
    static float3 paint(float3 p, float part, constant Figure &f) {
        float3 q = inHead(p, f);
        int k = int(part);
        if (k == HAIR) {
            float3 c = mix(LILAC, BLUE, smoothstep(0.62, 1.45, q.y + 0.55 * q.x));
            return mix(c, VIOLET, 0.75 * smoothstep(0.30, 1.0, q.x - 0.30 * (q.y - 0.8)));
        }
        if (k == BAND) {
            float a = atan2(q.x, q.y - 0.42);       // 0 on top, to the right
            float3 c = mix(BLUE, LILAC, smoothstep(0.35, 0.80, abs(a)));
            return mix(c, a < 0.0 ? ROSE : CORAL, smoothstep(0.75, 1.30, abs(a)));
        }
        if (k == CUSHION) {
            float y = q.y - 0.12;
            return q.x < 0.0 ? mix(VIOLET, BLUE, smoothstep(-0.55, 0.30, y))
                             : mix(mix(float3(0.72, 0.50, 0.74), ROSE * float3(0.96, 1.06, 0.98), smoothstep(-0.6, -0.1, y)), MINT * float3(1.15, 1.02, 1.0), smoothstep(0.02, 0.50, y));
        }
        if (k == SHELL) {
            float y = q.y - 0.12;
            return mix(mix(CORAL * float3(1.0, 1.15, 1.2), LILAC, smoothstep(-0.42, -0.05, y)), MINT * (q.x < 0.0 ? float3(1.2, 1.04, 1.04) : float3(0.86, 0.97, 0.97)), smoothstep(-0.12, 0.28, y));
        }
        if (k == INK) return float3(0.17, 0.12, 0.16);
        if (k == MOUTH) return mix(float3(0.19, 0.11, 0.14), float3(0.80, 0.36, 0.38), smoothstep(0.35, 0.8, f.more.z) * smoothstep(-0.37, -0.41, q.y + 0.10 * (f.more.z - 0.5) + 0.8 * q.x * q.x));
        float more = fract(part); bool right = more > 0.2, trim = more - (right ? 0.25 : 0.0) > 0.05;
        if (k == SHIRT) return mix(VIOLET, float3(0.52, 0.66, 0.82), smoothstep(-3.5, -2.0, p.y)) * (trim ? float3(0.95, 0.96, 1.0) : float3(1.0));
        if (k == SLEEVE) {
            int i = right ? 1 : 0;
            if (trim) return CORAL * float3(0.98, 0.93, 0.95);
            float3 a = f.shoulder[i].xyz, b = f.elbow[i].xyz, w = f.wrist[i].xyz;
            float u = clamp(dot(p - a, b - a) / dot(b - a, b - a), 0.0, 1.0), v = clamp(dot(p - b, w - b) / dot(w - b, w - b), 0.0, 1.0);
            float3 c = mix(float3(0.54, 0.64, 0.82), LILAC * float3(0.95, 0.9, 1.0), smoothstep(0.25, 1.0, u));
            // Only what belongs to the lower arm.
            float upper = length(p - a - (b - a) * u), lower = length(p - b - (w - b) * v);
            return mix(c, CORAL, smoothstep(0.0, 0.55, v) * smoothstep(-0.12, 0.12, upper - lower));
        }
        if (k == TABLE) return mix(mix(LILAC, VIOLET * 1.12, smoothstep(-3.6, -2.0, p.x)), mix(BLUE, MINT, smoothstep(0.6, 2.6, p.x)), smoothstep(-1.6, 0.8, p.x));
        if (k == DECK) {
            float slot = box(float3(p.x, 0.0, p.z - 2.10), float3(0.27, 1.0, 0.030), 0.02);
            float3 c = mix(mix(LILAC, ROSE, smoothstep(-1.0, -2.0, p.x)), mix(BLUE, MINT, smoothstep(0.4, 1.7, p.x)), smoothstep(-0.9, 0.7, p.x));
            return mix(c, float3(0.24, 0.20, 0.30), p.y > TOP + 0.3 ? 1.0 - smoothstep(-0.01, 0.01, slot) : 0.0);
        }
        if (k == VINYL || k == LABEL) {
            float2 d = float2(abs(p.x) - RECORD.x, p.z - RECORD.y); d.x *= p.x < 0.0 ? -1.0 : 1.0;
            float turn = atan2(d.y, d.x) + (p.x < 0.0 ? f.props.y : f.props.z), wide = length(d);
            if (k == LABEL) return mix(p.x < 0.0 ? ROSE : float3(0.93, 0.80, 0.52), p.x < 0.0 ? BLUE : MINT, smoothstep(-0.12, 0.12, sin(turn)));
            // Grooves, and a sheen and a chalk mark that turn with it.
            float3 c = float3(0.23, 0.19, 0.26) * (1.0 + 0.16 * fine(f) * sin(95.0 * wide) + 0.35 * pow(abs(cos(turn)), 24.0));
            return mix(c, float3(0.92, 0.88, 0.94), (1.0 - smoothstep(0.045, 0.060, abs(sin(0.5 * turn)) * wide * 2.0)) * smoothstep(0.50, 0.52, wide) * smoothstep(0.68, 0.66, wide));
        }
        if (k == KNOB) { float m = fract(part); return m < 0.1 ? float3(0.85, 0.83, 0.88) : m < 0.25 ? CORAL : m < 0.35 ? ROSE : m < 0.45 ? MINT : m < 0.55 ? float3(0.93, 0.80, 0.52) : m < 0.65 ? LILAC * 1.08 : MINT; }
        if (k == STEM) return mix(BLUE, ROSE, smoothstep(TOP + 0.15, TOP + 1.35, p.y));
        if (k == SHADE) return float3(1.0, 0.92, 0.72);
        if (k == LEAF) return mix(float3(0.40, 0.62, 0.54), float3(0.55, 0.75, 0.64), smoothstep(TOP + 0.6, TOP + 1.9, p.y) * 0.7 + 0.4 * fract(part));
        if (k == POT) return float3(0.84, 0.57, 0.48);
        if (k == SOIL) return float3(0.36, 0.26, 0.26);
        if (k == COVER) { float3 b = inBook(p, f); return mix(mix(MINT, ROSE, smoothstep(-0.62, 0.35, b.y)), MINT * 0.9, 1.0 - smoothstep(0.06, 0.09, abs(b.x))); }
        if (k == PAGE) return float3(0.95, 0.92, 0.90);
        if (k == PENCIL) {
            float along = dot(p - f.pencil[0].xyz, normalize(f.pencil[1].xyz - f.pencil[0].xyz)), whole = length(f.pencil[1].xyz - f.pencil[0].xyz);
            return along < 0.07 ? float3(0.25, 0.20, 0.26) : along < 0.19 ? float3(0.90, 0.78, 0.64) : along > whole - 0.10 ? ROSE : along > whole - 0.17 ? BLUE : float3(0.93, 0.70, 0.52);
        }
        // Skin; rosier towards the chin and on the cheeks.
        float3 c = CREAM;
        if (k == HAND) {
            // Rosier at the fingertips.
            c *= float3(0.985, 0.955, 0.94);
            c = mix(c, float3(0.91, 0.67, 0.59), 0.42 * smoothstep(0.34, 0.66, inHand(p, f, right ? 1 : 0).y));
        }
        if (k == SKIN) {
            c = mix(c, float3(0.90, 0.64, 0.57), 0.26 * smoothstep(-0.35, -1.0, q.y));
            float cheek = length((float2(abs(q.x), q.y) - float2(0.56, -0.13)) * float2(1.0, 1.25));
            c = mix(c, float3(0.95, 0.60, 0.53), 0.13 * (1.0 - smoothstep(0.05, 0.30, cheek)));
        }
        return c;
    }

    // How much of the light gets to `p`: soft at the edges. No softer than 0.3, as further from a part than
    // that `shape` only knows roughly where it is.
    static float seen(float3 p, float3 way, constant Figure &f) {
        // Each point starts elsewhere, so the steps melt into the grain instead of drawing lines.
        float own = 0.5 + 0.5 * fract(sin(dot(floor(p * 260.0), float3(12.99, 78.23, 37.72))) * 43758.55), r = 1.0, t = 0.075 * own;
        for (int i = 0; i < 18; i++) {
            float d = shape(p + way * t, f).x;
            r = min(r, 0.5 + 0.5 * d / min(0.28 * t, 0.30));
            if (r < 0.0) break;
            t += clamp(d * (0.6 + 0.4 * own), 0.04, 0.26);
            if (t > 2.6) break;
        }
        r = clamp(r, 0.0, 1.0);
        return r * r * (3.0 - 2.0 * r);
    }
    static float hollow(float3 p, float3 n, constant Figure &f) {
        float o = 0.0, w = 1.0;
        for (int i = 1; i <= 4; i++) { float h = 0.075 * float(i); o += w * (h - shape(p + n * h, f).x); w *= 0.62; }
        return clamp(1.0 - 1.05 * o, 0.0, 1.0);
    }

    // One big soft light from the top left, shadows that keep their colour, and a fine dry grain.
    static float3 clay(float3 p, float3 ray, float part, float pixel, constant Figure &f) {
        float3 n = slope(p, f), base = paint(p, part, f);
        int k = int(part);
        bool polished = k == INK || k == MOUTH;
        // The marks of the hands that made it stay in place on each part.
        int side = fract(part) > 0.2 ? 1 : 0;
        float3 q = k < SHIRT ? inHead(p, f) : k == HAND ? inHand(p, f, side) : k == SLEEVE ? p - f.elbow[side].xyz : p;
        // Shaped by hand, so never quite even. Where a grain is smaller than a pixel it is left out.
        float grain = 0.0;
        if (!polished) {
            float e = 0.03; float g = noise(q * 3.1);
            float3 dents = float3(noise((q + float3(e, 0, 0)) * 3.1), noise((q + float3(0, e, 0)) * 3.1), noise((q + float3(0, 0, e)) * 3.1)) - g;
            n = normalize(n - 0.26 * dents);
            if (k == SHIRT || k == SLEEVE) {
                // The cloth is worked a little finer.
                float s = 7.0, e2 = 0.03; float3 m = q + 5.0; float g2 = noise(m * s);
                float3 press = float3(noise((m + float3(e2, 0, 0)) * s), noise((m + float3(0, e2, 0)) * s), noise((m + float3(0, 0, e2)) * s)) - g2;
                n = normalize(n - 0.13 * fine(f) * press);
            }
            grain = noise(q * 62.0) * (1.0 - smoothstep(0.004, 0.016, pixel));
        }
        // The lampshade shines by itself.
        if (k == SHADE) {
            float up = (p.y - TOP - 1.30) / 0.96, rim = pow(1.0 - max(dot(n, -ray), 0.0), 2.0);
            return mix(float3(1.0, 0.95, 0.80), float3(0.99, 0.84, 0.62), clamp(0.55 * abs(up - 0.4) + 0.75 * rim, 0.0, 1.0)) * (1.0 + 0.03 * grain);
        }
        float3 light = normalize(float3(-0.62, 0.52, 0.60));
        float ao = hollow(p, n, f), sun = polished ? 1.0 : seen(p + n * 0.02, light, f);
        float lit = smoothstep(-0.44, 1.06, dot(n, light)) * mix(0.50, 1.0, sun);
        float sky = 0.5 + 0.5 * n.y, facing = max(dot(n, -ray), 0.0);

        float grey = dot(base, float3(0.3, 0.5, 0.2));
        float3 rich = max(mix(float3(grey), base, 1.05), 0.0);
        bool skin = k == SKIN || k == HAND || k == NECK;
        float3 shaded = rich * (skin ? float3(0.68, 0.56, 0.51) : float3(0.61, 0.54, 0.65));
        float3 col = mix(shaded, base * 1.03 + 0.03, lit);
        // Light goes a little way into the clay: it is warmest where the shadow begins.
        col += rich * float3(0.045, 0.015, 0.012) * (1.0 - abs(2.0 * lit - 0.9)) * (skin ? 1.0 : 0.4);
        col += base * (0.05 * sky + float3(0.10, 0.05, 0.05) * (1.0 - sky) * (1.0 - lit));
        col *= mix(skin ? float3(0.62, 0.46, 0.44) : float3(0.50, 0.44, 0.60), float3(1.0), ao);
        if (f.props.x > 0.5) {
            // Its warm light falls on what is near.
            float3 to = LAMP + float3(0.0, 1.55, 0.0) - p; float far2 = dot(to, to);
            col += base * float3(0.62, 0.40, 0.16) * (0.25 + 0.75 * max(dot(n, to) / sqrt(far2), 0.0)) * ao / (0.7 + far2);
        }
        // Its dry skin catches the light at the edge.
        col += mix(base, float3(1.0), 0.35) * 0.20 * pow(1.0 - facing, 3.0) * (0.35 + 0.65 * lit);
        float3 between = normalize(light - ray);
        float shine = max(dot(n, between), 0.0);
        if (polished) col += (k == MOUTH ? 0.10 : 0.55) * pow(shine, 70.0) + 0.05 * pow(shine, 8.0);
        else col += float3(1.0, 0.97, 0.94) * 0.055 * pow(shine, 9.0) * sun;
        col *= 1.0 + 0.030 * grain;
        return col / (1.0 + max(max(col.r, max(col.g, col.b)) - 0.9, 0.0));
    }

    // MARK: The notes and stars around it. Flat ones, with rounded edges.

    static float rod(float2 p, float2 a, float2 b, float r) { float2 d = b - a; return length(p - a - d * clamp(dot(p - a, d) / dot(d, d), 0.0, 1.0)) - r; }
    static float bead(float2 p, float2 c) { p -= c; p = float2(p.x * 0.94 + p.y * 0.34, p.y * 0.94 - p.x * 0.34); return (length(p / float2(0.112, 0.092)) - 1.0) * 0.092; }
    static float single(float2 p) {
        return min(min(bead(p, float2(-0.05, -0.17)), rod(p, float2(0.035, -0.16), float2(0.035, 0.22), 0.036)), min(rod(p, float2(0.035, 0.215), float2(0.13, 0.15), 0.040), rod(p, float2(0.13, 0.15), float2(0.155, 0.06), 0.034)));
    }
    static float pair(float2 p) {
        float d = min(bead(p, float2(-0.17, -0.19)), bead(p, float2(0.12, -0.15)));
        d = min(d, min(rod(p, float2(-0.085, -0.18), float2(-0.085, 0.16), 0.036), rod(p, float2(0.205, -0.14), float2(0.205, 0.20), 0.036)));
        return min(d, rod(p, float2(-0.085, 0.155), float2(0.205, 0.195), 0.052));
    }
    static float star(float2 p) { p = abs(p); return (pow(pow(p.x + 1e-4, 0.80) + pow(p.y + 1e-4, 0.80), 1.0 / 0.80) - 0.115) * 0.62 - 0.018; }
    static float mark(float2 p, int kind) { return kind == 0 ? single(p) : kind == 1 ? pair(p) : star(p); }

    // x, y, size, kind.
    constant float4 MARKS[11] = {
        float4(-1.56, 1.02, 0.95, 0), float4(1.76, 0.96, 0.95, 1), float4(-1.18, -0.92, 1.0, 1), float4(1.20, -1.05, 1.0, 1),
        float4(1.27, 1.60, 1.0, 2), float4(-1.62, -0.58, 1.0, 2), float4(1.66, -0.68, 0.9, 2), float4(-1.95, 0.33, 0.55, 2),
        float4(1.83, 0.45, 0.5, 2), float4(-0.76, -1.12, 0.5, 2), float4(0.68, -1.27, 0.5, 2) };

    static float4 marks(float2 at, float pixel, constant Figure &f) {
        float4 sum = 0; float t = f.look.z;
        for (int i = 0; i < 11; i++) {
            float4 m = MARKS[i]; float own = float(i) * 1.7;
            float2 c = m.xy + float2(0.05 * sin(0.9 * t + own), 0.07 * sin(1.3 * t + 2.0 * own));
            float a = 0.16 * sin(1.1 * t + own), size = m.w > 1.5 ? m.z * (0.85 + 0.25 * sin(2.2 * t + 3.0 * own)) : m.z * (1.0 + 0.08 * exp(-4.0 * fract(f.more.w)));
            float2 p = (at - c) / size;
            if (dot(p, p) > 0.14) continue;
            p = float2(p.x * cos(a) - p.y * sin(a), p.x * sin(a) + p.y * cos(a));
            int kind = int(m.w); float d = mark(p, kind), cover = clamp(0.5 - d * size / pixel, 0.0, 1.0) * f.look.y;
            if (cover <= 0.0) continue;
            const float e = 0.006;
            float2 g = float2(mark(p + float2(e, 0), kind) - d, mark(p + float2(0, e), kind) - d) / e;
            float rim = 1.0 - clamp(-d / 0.045, 0.0, 1.0);
            float3 n = normalize(float3(g * rim * 1.1, 1.0));
            float3 one = i % 3 == 0 ? BLUE : i % 3 == 1 ? ROSE : LILAC, two = i % 3 == 0 ? ROSE : i % 3 == 1 ? MINT : BLUE;
            float3 col = mix(one, two, smoothstep(-0.2, 0.2, p.x + p.y)) * mix(0.62, 1.08, smoothstep(-0.2, 1.0, dot(n, normalize(float3(-0.52, 0.62, 0.66)))));
            sum = mix(sum, float4(min(col, 1.0), 1.0), cover);
        }
        return sum;
    }

    // MARK: Drawing

    struct Flat { float4 position [[position]]; };
    vertex Flat characterVertex(uint i [[vertex_id]]) { return { float4(i == 1 ? 3 : -1, i == 2 ? 3 : -1, 0, 1) }; }

    static float4 one(float2 at, float pixel, constant Figure &f) {
        // Seen from far away, so that it is hardly bent.
        float away = f.camera.x;
        float3 eye = float3(0.0, f.view.w + f.camera.y, away), aim = float3(at.x, at.y + f.view.w, 0.0), ray = normalize(aim - eye);
        // It lives between these two.
        float t = away - f.camera.z, end = away + f.camera.w, best = 1e3, where = t; bool hit = false;
        for (int i = 0; i < 90 && t < end; i++) {
            float d = shape(eye + ray * t, f).x, wide = d / (pixel * t / away);
            if (wide < best) { best = wide; where = t; }
            if (d < max(0.0012, 0.05 * pixel)) { hit = true; break; }
            t += d * 0.88;
            // Along an edge it may take more steps than there are: it is there all the same.
            if (i == 89 && t < end && wide < 8.0) hit = true;
        }
        float cover = hit ? 1.0 : clamp(1.0 - best, 0.0, 1.0);
        float4 behind = f.look.y > 0.01 ? marks(at + float2(0.0, f.view.w), pixel, f) : float4(0);
        if (cover <= 0.0) return behind;
        float3 p = eye + ray * (hit ? t : where);
        float3 col = clay(p, ray, shape(p, f).y, pixel, f);
        return float4(col, 1.0) * cover + behind * (1.0 - cover);
    }

    fragment float4 characterFragment(Flat in [[stage_in]], constant Figure &f [[buffer(0)]]) {
        int n = max(int(f.look.w), 1); float pixel = f.view.z / f.view.y;
        float4 sum = 0;
        for (int y = 0; y < n; y++) for (int x = 0; x < n; x++) {
            float2 at = floor(in.position.xy) + (float2(x, y) + 0.5) / float(n) - 0.5 * f.view.xy;
            sum += one(float2(at.x, -at.y) * pixel, pixel / float(n), f);
        }
        return sum / float(n * n);
    }
    """
}
