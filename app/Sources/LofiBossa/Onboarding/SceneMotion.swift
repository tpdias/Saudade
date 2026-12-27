import SwiftUI

/// Drawn over a place's clay scene: the parts of it that move, as much as its sound does just then.
/// Rain falls behind the window, the sea rolls, the fire flickers and lights the room, a car's
/// headlights pass, a cup steams. Nothing while it is silent, with Reduce Motion, with Visual
/// Effects off or in Low Power Mode. Paused, it holds still: while a song is written, the work goes
/// to that.
struct SceneMotion: View {
    let place: Feeling.Place
    let image: CGImage
    let sound: OpeningSound
    let isPaused: Bool
    @AppStorage(NoteEffectsMode.storageKey) private var effects = NoteEffectsMode.full.rawValue
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if !reduceMotion, !ProcessInfo.processInfo.isLowPowerModeEnabled, effects != NoteEffectsMode.off.rawValue {
            TimelineView(.animation(minimumInterval: 1 / 24, paused: isPaused)) { timeline in
                Canvas { context, size in
                    let motion = sound.motion
                    guard motion.strength > 0.001 || motion.event > 0.001 else { return }
                    Scene(context: context, size: size, image: context.resolve(Image(decorative: image, scale: 1)),
                          time: timeline.date.timeIntervalSinceReferenceDate, strength: motion.strength, event: motion.event).draw(place)
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    /// One moment of it. Places are fractions of the picture, a square that fills the frame.
    private struct Scene {
        let context: GraphicsContext
        let size: CGSize
        let image: GraphicsContext.ResolvedImage
        let time: Double, strength: Double, event: Double

        private var side: CGFloat { max(size.width, size.height) }
        private var frame: CGRect { CGRect(x: (size.width - side) / 2, y: (size.height - side) / 2, width: side, height: side) }
        private func rect(_ x: ClosedRange<Double>, _ y: ClosedRange<Double>) -> CGRect {
            CGRect(x: frame.minX + x.lowerBound * side, y: frame.minY + y.lowerBound * side,
                   width: (x.upperBound - x.lowerBound) * side, height: (y.upperBound - y.lowerBound) * side)
        }

        func draw(_ place: Feeling.Place) {
            switch place {
            case .rain:
                rain()
                sway(rect(0.285...0.335, 0.595...0.665), by: 0.003, waves: 1.2, speed: 1.6)
            case .sea: sea()
            case .fire:
                sway(rect(0.135...0.285, 0.44...0.645), by: 0.004 + 0.007 * strength, waves: 1.6, speed: 7, fromBase: true)
                light(Color(red: 1, green: 0.5, blue: 0.2), 0.03 + 0.05 * strength + 0.09 * event)
            case .road: light(Color(red: 0.95, green: 0.9, blue: 0.75), 0.16 * strength)
            case .kitchen: sway(rect(0.455...0.54, 0.475...0.575), by: 0.004 * strength, waves: 1.2, speed: 1.6)
            case .forest: break
            }
        }

        /// The whole room a little lighter.
        private func light(_ color: Color, _ amount: Double) {
            var c = context
            c.blendMode = .plusLighter
            c.fill(Path(CGRect(origin: .zero, size: size)), with: .color(color.opacity(amount)))
        }

        /// A piece of the picture in strips, each pushed aside a little by a wave that runs up it.
        /// `fromBase`: a flame, still at its foot.
        private func sway(_ area: CGRect, by amount: Double, waves: Double, speed: Double, fromBase: Bool = false) {
            let strips = 16, height = area.height / CGFloat(strips)
            for i in 0..<strips {
                let up = 1 - Double(i) / Double(strips - 1)
                // Still at the edges, so no seam shows.
                let reach = fromBase ? up * min((1 - up) * 8, 1) + up * 0.3 : sin(.pi * up)
                let push = CGFloat(amount * reach * sin(2 * .pi * waves * up - time * speed)) * side
                var c = context
                c.clip(to: Path(CGRect(x: area.minX, y: area.minY + CGFloat(i) * height, width: area.width, height: height + 0.5)))
                c.draw(image, in: frame.offsetBy(dx: push, dy: 0))
            }
        }

        private func sea() {
            // Not the person in front of it, nor the guitar.
            var person = Path(ellipseIn: rect(0.262...0.53, 0.335...0.565))
            person.addRect(rect(0.24...0.57, 0.52...0.72))
            person.addRect(rect(0.185...0.32, 0.53...0.65))
            let top = 0.362, bottom = 0.688, strips = 26
            for i in 0..<strips {
                let near = Double(i) / Double(strips - 1)
                let from = top + (bottom - top) * Double(i) / Double(strips), to = top + (bottom - top) * Double(i + 1) / Double(strips)
                // Longer and slower the nearer they are.
                let wave = sin(time * (1.5 - 0.5 * near) + near * 16) + 0.4 * sin(time * 0.9 + near * 41)
                let push = (0.0008 + 0.0042 * near) * (0.35 + strength) * wave * min((1 - near) * 6 + 0.1, 1)
                var c = context
                c.clip(to: person, options: .inverse)
                c.clip(to: Path(rect(0...1, from...(to + 0.001))))
                c.draw(image, in: frame.insetBy(dx: -0.006 * side, dy: 0).offsetBy(dx: push * side, dy: 0))
            }
        }

        private func rain() {
            let panes = [(rect(0.754...0.848, 0.236...0.371), RectangleCornerRadii(topLeading: 0.075 * side)),
                         (rect(0.861...0.955, 0.236...0.371), RectangleCornerRadii(topTrailing: 0.075 * side)),
                         (rect(0.747...0.845, 0.392...0.54), RectangleCornerRadii()), (rect(0.859...0.952, 0.392...0.54), RectangleCornerRadii())]
            var glass = Path()
            for (pane, corners) in panes { glass.addPath(UnevenRoundedRectangle(cornerRadii: corners).path(in: pane)) }
            var c = context
            c.clip(to: glass)
            let window = rect(0.74...0.96, 0.22...0.55)
            var streaks = Path()
            for i in 0..<30 {
                // The same drop all the way down, somewhere else the next time.
                let speed = 1.1 + 0.5 * fraction(i, 1), fall = time * speed + fraction(i, 2), round = fall.rounded(.down)
                let x = window.minX + window.width * fraction(i, 3 + Int(round.truncatingRemainder(dividingBy: 97)))
                let y = window.minY + window.height * (1.2 * (fall - round) - 0.1), length = window.height * (0.07 + 0.06 * fraction(i, 5))
                streaks.move(to: CGPoint(x: x, y: y))
                streaks.addLine(to: CGPoint(x: x - length * 0.12, y: y + length))
            }
            c.stroke(streaks, with: .color(.white.opacity(0.4 * strength)), style: StrokeStyle(lineWidth: max(side / 700, 0.8), lineCap: .round))
        }

        /// 0..<1, always the same for the same two numbers.
        private func fraction(_ a: Int, _ b: Int) -> Double {
            let v = sin(Double(a) * 12.9898 + Double(b) * 78.233) * 43758.5453
            return v - v.rounded(.down)
        }
    }
}
