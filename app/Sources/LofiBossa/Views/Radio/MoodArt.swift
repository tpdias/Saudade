import SwiftUI

/// The picture on a Radio song's sleeve: a small scene for its mood (rain on a study window,
/// morning coffee, a beach sunset, a night road, a fireplace), varied by the song so each one
/// gets its own. A mood's clay covers (`CoverArt.mood`, up to three takes, picked by `variant`)
/// come first; a mood without any is drawn here, with the light, the sky's colour and where
/// things sit changing with `variant`.
struct MoodArt: View {
    /// The mood's name (`ScenePreset.name`); an unknown one draws the style's record instead.
    let mood: String
    let style: MusicStyle
    let variant: UInt64

    var body: some View {
        if let image = CoverArt.mood(mood, variant: variant) {
            CoverImage(image: image)
        } else if let scene = MoodScene(name: mood) {
            Canvas { context, size in
                var random = SeededRandom(seed: variant &+ scene.salt)
                scene.draw(in: &context, size: size, random: &random)
            }
            .accessibilityHidden(true)
        } else {
            RadioDisc(style: style)
        }
    }
}

extension RadioSong {
    /// Different for every song, the same every time the same song is shown.
    var artVariant: UInt64 { UInt64(snapshot.seed) &* 0x9E37_79B9 &+ UInt64(id) }
}

/// SplitMix64: small, fast and the same on every platform.
struct SeededRandom {
    private var state: UInt64
    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    /// 0 ..< 1
    mutating func unit() -> Double { Double(next() >> 11) / Double(1 << 53) }
    mutating func range(_ low: Double, _ high: Double) -> Double { low + (high - low) * unit() }
}

private enum MoodScene {
    case rainyStudy, morningCoffee, beachSunset, lateNightDrive, cozyFireplace

    init?(name: String) {
        switch name {
        case "Rainy study": self = .rainyStudy
        case "Morning coffee": self = .morningCoffee
        case "Beach sunset": self = .beachSunset
        case "Late night drive": self = .lateNightDrive
        case "Cozy fireplace": self = .cozyFireplace
        default: return nil
        }
    }

    var salt: UInt64 {
        switch self {
        case .rainyStudy: 11
        case .morningCoffee: 23
        case .beachSunset: 37
        case .lateNightDrive: 41
        case .cozyFireplace: 53
        }
    }

    func draw(in context: inout GraphicsContext, size: CGSize, random: inout SeededRandom) {
        let w = size.width, h = size.height
        let all = Path(CGRect(origin: .zero, size: size))
        func hsb(_ hue: Double, _ s: Double, _ b: Double, _ a: Double = 1) -> Color {
            Color(hue: hue.truncatingRemainder(dividingBy: 1), saturation: s, brightness: b, opacity: a)
        }
        func vertical(_ colors: [Color]) -> GraphicsContext.Shading {
            .linearGradient(Gradient(colors: colors), startPoint: .zero, endPoint: CGPoint(x: 0, y: h))
        }
        func glow(_ color: Color, at p: CGPoint, radius: Double) {
            context.fill(all, with: .radialGradient(Gradient(colors: [color, color.opacity(0)]),
                                                    center: p, startRadius: 0, endRadius: radius))
        }
        func disc(_ p: CGPoint, _ r: Double) -> Path {
            Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2))
        }

        switch self {
        case .rainyStudy:
            // Night through a rainy window: city lights blurred behind the glass, a warm lamp inside.
            let hue = random.range(0.62, 0.74)
            context.fill(all, with: vertical([hsb(hue, 0.55, 0.22), hsb(hue + 0.04, 0.45, 0.38)]))
            for _ in 0..<14 {
                let p = CGPoint(x: random.range(0, w), y: random.range(h * 0.45, h * 0.95))
                let warm = random.unit() < 0.6
                glow(warm ? hsb(random.range(0.08, 0.14), 0.7, 1, 0.55) : hsb(hue, 0.4, 1, 0.4),
                     at: p, radius: random.range(w * 0.03, w * 0.09))
            }
            let lampLeft = random.unit() < 0.5
            glow(hsb(0.1, 0.65, 1, 0.5), at: CGPoint(x: lampLeft ? w * 0.08 : w * 0.92, y: h * 0.9), radius: w * 0.55)
            var rain = Path()
            for _ in 0..<70 {
                let x = random.range(-0.1 * w, w), y = random.range(0, h), len = random.range(0.03, 0.08) * h
                rain.move(to: CGPoint(x: x, y: y))
                rain.addLine(to: CGPoint(x: x + len * 0.18, y: y + len))
            }
            context.stroke(rain, with: .color(.white.opacity(0.32)), style: StrokeStyle(lineWidth: max(1, w * 0.004), lineCap: .round))
            for _ in 0..<18 {
                context.fill(disc(CGPoint(x: random.range(0, w), y: random.range(0, h)), random.range(0.006, 0.016) * w),
                             with: .color(.white.opacity(0.45)))
            }
            // The window frame.
            var frame = Path()
            let bar = w * 0.035
            frame.addRect(CGRect(x: w / 2 - bar / 2, y: 0, width: bar, height: h))
            frame.addRect(CGRect(x: 0, y: h * random.range(0.4, 0.5), width: w, height: bar))
            context.fill(frame, with: .color(hsb(hue, 0.5, 0.1, 0.9)))

        case .morningCoffee:
            // A sunny window sill: warm sky, the sun, a cup with steam.
            let hue = random.range(0.05, 0.11)
            context.fill(all, with: vertical([hsb(hue + 0.03, 0.35, 1), hsb(hue, 0.55, 0.97)]))
            let sun = CGPoint(x: random.range(0.2, 0.8) * w, y: random.range(0.18, 0.35) * h)
            glow(hsb(0.12, 0.5, 1, 0.6), at: sun, radius: w * 0.35)
            context.fill(disc(sun, w * 0.11), with: .color(hsb(0.11, 0.75, 1)))
            let sill = h * 0.74
            context.fill(Path(CGRect(x: 0, y: sill, width: w, height: h - sill)),
                         with: .color(hsb(hue - 0.02, 0.55, 0.55)))
            // The cup.
            let cupX = random.range(0.3, 0.6) * w, cupW = w * 0.28, cupH = h * 0.2
            let cup = CGRect(x: cupX, y: sill - cupH, width: cupW, height: cupH)
            let cupColor = [hsb(0.0, 0.0, 0.97), hsb(random.range(0.5, 0.62), 0.45, 0.55), hsb(0.02, 0.6, 0.7)][Int(random.unit() * 3)]
            context.fill(Path(roundedRect: cup, cornerRadius: cupW * 0.18), with: .color(cupColor))
            var handle = Path()
            handle.addEllipse(in: CGRect(x: cup.maxX - cupW * 0.08, y: cup.minY + cupH * 0.22, width: cupW * 0.32, height: cupH * 0.48))
            context.stroke(handle, with: .color(cupColor), lineWidth: w * 0.03)
            context.fill(Path(CGRect(x: cup.minX - cupW * 0.15, y: sill - h * 0.012, width: cupW * 1.6, height: h * 0.02)),
                         with: .color(cupColor.opacity(0.8)))
            var steam = Path()
            for i in 0..<3 {
                let x = cup.minX + cupW * (0.25 + 0.25 * Double(i)), sway = random.range(0.02, 0.05) * w
                steam.move(to: CGPoint(x: x, y: cup.minY - h * 0.03))
                steam.addCurve(to: CGPoint(x: x, y: cup.minY - h * 0.24),
                               control1: CGPoint(x: x + sway, y: cup.minY - h * 0.1),
                               control2: CGPoint(x: x - sway, y: cup.minY - h * 0.16))
            }
            context.stroke(steam, with: .color(.white.opacity(0.75)), style: StrokeStyle(lineWidth: w * 0.018, lineCap: .round))

        case .beachSunset:
            // The sun on the horizon, its path on the sea, a few birds.
            let warm = random.range(0.0, 0.07)
            let horizon = random.range(0.52, 0.62) * h
            context.fill(Path(CGRect(x: 0, y: 0, width: w, height: horizon)),
                         with: .linearGradient(Gradient(colors: [hsb(random.range(0.72, 0.8), 0.45, 0.55), hsb(0.95 + warm, 0.5, 0.95), hsb(0.08 + warm, 0.7, 1)]),
                                               startPoint: .zero, endPoint: CGPoint(x: 0, y: horizon)))
            let sunX = random.range(0.25, 0.75) * w, sunR = w * random.range(0.12, 0.17)
            glow(hsb(0.1, 0.6, 1, 0.45), at: CGPoint(x: sunX, y: horizon), radius: w * 0.4)
            context.drawLayer { layer in
                layer.clip(to: Path(CGRect(x: 0, y: 0, width: w, height: horizon)))
                layer.fill(disc(CGPoint(x: sunX, y: horizon + sunR * random.range(0.1, 0.5)), sunR), with: .color(hsb(0.07, 0.85, 1)))
            }
            context.fill(Path(CGRect(x: 0, y: horizon, width: w, height: h - horizon)),
                         with: .linearGradient(Gradient(colors: [hsb(0.6, 0.55, 0.5), hsb(0.62, 0.65, 0.3)]),
                                               startPoint: CGPoint(x: 0, y: horizon), endPoint: CGPoint(x: 0, y: h)))
            var path = Path()
            var y = horizon + h * 0.02
            while y < h {
                let spread = (y - horizon) / (h - horizon) * w * 0.25 + w * 0.05
                let x = sunX + random.range(-0.3, 0.3) * spread
                path.addRoundedRect(in: CGRect(x: x - spread / 2, y: y, width: spread * random.range(0.5, 1), height: h * 0.012),
                                    cornerSize: CGSize(width: h * 0.006, height: h * 0.006))
                y += h * random.range(0.03, 0.05)
            }
            context.fill(path, with: .color(hsb(0.1, 0.5, 1, 0.75)))
            var birds = Path()
            for _ in 0..<Int(random.range(2, 5)) {
                let p = CGPoint(x: random.range(0.1, 0.9) * w, y: random.range(0.12, 0.35) * h), s = w * random.range(0.025, 0.04)
                birds.move(to: CGPoint(x: p.x - s, y: p.y - s * 0.4))
                birds.addQuadCurve(to: p, control: CGPoint(x: p.x - s * 0.5, y: p.y - s * 0.7))
                birds.addQuadCurve(to: CGPoint(x: p.x + s, y: p.y - s * 0.4), control: CGPoint(x: p.x + s * 0.5, y: p.y - s * 0.7))
            }
            context.stroke(birds, with: .color(hsb(0.75, 0.4, 0.25, 0.8)), style: StrokeStyle(lineWidth: w * 0.008, lineCap: .round))

        case .lateNightDrive:
            // A road into the hills under the stars and a moon, the city glowing far off.
            let hue = random.range(0.64, 0.75)
            context.fill(all, with: vertical([hsb(hue, 0.7, 0.12), hsb(hue + 0.05, 0.6, 0.32)]))
            for _ in 0..<45 {
                context.fill(disc(CGPoint(x: random.range(0, w), y: random.range(0, h * 0.55)), random.range(0.002, 0.006) * w),
                             with: .color(.white.opacity(random.range(0.4, 0.95))))
            }
            let moon = CGPoint(x: random.range(0.15, 0.85) * w, y: random.range(0.12, 0.28) * h), moonR = w * 0.07
            glow(hsb(0.14, 0.15, 1, 0.35), at: moon, radius: moonR * 4)
            context.drawLayer { layer in
                layer.fill(disc(moon, moonR), with: .color(hsb(0.13, 0.15, 1)))
                layer.blendMode = .destinationOut
                let bite = random.range(0.4, 1.4)
                layer.fill(disc(CGPoint(x: moon.x + moonR * bite, y: moon.y - moonR * 0.3), moonR), with: .color(.black))
            }
            let horizon = h * random.range(0.58, 0.66)
            glow(hsb(random.range(0.02, 0.1), 0.7, 1, 0.45), at: CGPoint(x: random.range(0.2, 0.8) * w, y: horizon), radius: w * 0.4)
            var hills = Path()
            hills.move(to: CGPoint(x: 0, y: h))
            var x = 0.0
            hills.addLine(to: CGPoint(x: 0, y: horizon - h * random.range(0, 0.08)))
            while x < w {
                let next = x + w * random.range(0.2, 0.4)
                hills.addQuadCurve(to: CGPoint(x: next, y: horizon - h * random.range(0, 0.08)),
                                   control: CGPoint(x: (x + next) / 2, y: horizon - h * random.range(0.06, 0.16)))
                x = next
            }
            hills.addLine(to: CGPoint(x: w, y: h))
            context.fill(hills, with: .color(hsb(hue, 0.6, 0.08)))
            let vanish = CGPoint(x: w * random.range(0.4, 0.6), y: horizon)
            var road = Path()
            road.move(to: CGPoint(x: vanish.x - w * 0.01, y: vanish.y))
            road.addLine(to: CGPoint(x: vanish.x + w * 0.01, y: vanish.y))
            road.addLine(to: CGPoint(x: w * 0.85, y: h))
            road.addLine(to: CGPoint(x: w * 0.15, y: h))
            context.fill(road, with: .color(hsb(hue, 0.3, 0.18)))
            var dashes = Path()
            var t = 0.08
            while t < 1 {
                let y0 = vanish.y + (h - vanish.y) * t, y1 = vanish.y + (h - vanish.y) * min(1, t * 1.25)
                let x0 = vanish.x + (w * 0.5 - vanish.x) * t, x1 = vanish.x + (w * 0.5 - vanish.x) * min(1, t * 1.25)
                dashes.move(to: CGPoint(x: x0, y: y0))
                dashes.addLine(to: CGPoint(x: x1, y: y1))
                t *= 1.6
            }
            context.stroke(dashes, with: .color(hsb(0.13, 0.6, 1, 0.85)), style: StrokeStyle(lineWidth: w * 0.012, lineCap: .round))

        case .cozyFireplace:
            // A fire in a dark room, its glow on the walls.
            let hue = random.range(0.02, 0.06)
            context.fill(all, with: vertical([hsb(hue, 0.6, 0.14), hsb(hue, 0.65, 0.26)]))
            let base = CGPoint(x: w * random.range(0.42, 0.58), y: h * 0.82)
            glow(hsb(0.07, 0.8, 1, 0.55), at: base, radius: w * random.range(0.55, 0.75))
            // The hearth's arch.
            var arch = Path()
            let archW = w * 0.62, archH = h * 0.5
            arch.addRoundedRect(in: CGRect(x: base.x - archW / 2, y: base.y - archH, width: archW, height: archH + h * 0.06),
                                cornerSize: CGSize(width: archW * 0.22, height: archW * 0.22))
            context.stroke(arch, with: .color(hsb(hue, 0.5, 0.35)), lineWidth: w * 0.05)
            // Logs.
            var logs = Path()
            logs.addRoundedRect(in: CGRect(x: base.x - w * 0.2, y: base.y - h * 0.04, width: w * 0.4, height: h * 0.06), cornerSize: CGSize(width: h * 0.03, height: h * 0.03))
            context.fill(logs, with: .color(hsb(0.05, 0.6, 0.25)))
            // Flames: three layers, each a few tongues.
            for (scale, color) in [(1.0, hsb(0.03, 0.85, 1)), (0.7, hsb(0.08, 0.85, 1)), (0.4, hsb(0.13, 0.6, 1))] {
                var flames = Path()
                for _ in 0..<3 {
                    let cx = base.x + random.range(-0.11, 0.11) * w * scale
                    let fw = w * random.range(0.08, 0.13) * scale, fh = h * random.range(0.22, 0.34) * scale
                    let top = CGPoint(x: cx + random.range(-0.03, 0.03) * w, y: base.y - h * 0.03 - fh)
                    flames.move(to: CGPoint(x: cx - fw, y: base.y - h * 0.03))
                    flames.addQuadCurve(to: top, control: CGPoint(x: cx - fw * 1.1, y: base.y - fh * 0.6))
                    flames.addQuadCurve(to: CGPoint(x: cx + fw, y: base.y - h * 0.03), control: CGPoint(x: cx + fw * 1.1, y: base.y - fh * 0.6))
                    flames.closeSubpath()
                }
                context.fill(flames, with: .color(color))
            }
            for _ in 0..<10 {
                context.fill(disc(CGPoint(x: base.x + random.range(-0.2, 0.2) * w, y: base.y - random.range(0.3, 0.6) * h),
                                  random.range(0.004, 0.009) * w), with: .color(hsb(0.1, 0.7, 1, random.range(0.5, 0.9))))
            }
        }
    }
}
