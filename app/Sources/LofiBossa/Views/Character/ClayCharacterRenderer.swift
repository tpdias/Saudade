import CoreGraphics
import Metal
import simd

/// Draws the clay character in any pose. As with the Mixer's clay, the shader is compiled when the
/// first one shows, as the project has no Metal build step.
final class ClayCharacterRenderer: @unchecked Sendable {
    /// How much of it there is to see.
    enum Shot {
        case head, bust
        /// Behind its table, with the lamp, the plant and the deck.
        case desk
        /// Height of what is seen, and where its middle is, in heads. The head's fits its notes too.
        var height: Float { switch self { case .head: 3.55; case .bust: 5.8; case .desk: 7.1 } }
        var middle: Float { switch self { case .head: 0.24; case .bust: -1.03; case .desk: -1.52 } }
        var aspectRatio: Double { switch self { case .head: 1.2; case .bust: 0.9; case .desk: 1.26 } }
    }

    /// The character as the shader reads it: only groups of four, so both sides agree on the layout.
    struct Figure {
        typealias Pair = (SIMD4<Float>, SIMD4<Float>)
        var view = SIMD4<Float>(), look = SIMD4<Float>()
        var headX = SIMD4<Float>(), headY = SIMD4<Float>(), headZ = SIMD4<Float>(), headAt = SIMD4<Float>()
        var face = SIMD4<Float>(), more = SIMD4<Float>(), body = SIMD4<Float>()
        var shoulder: Pair = (.zero, .zero), elbow: Pair = (.zero, .zero), wrist: Pair = (.zero, .zero)
        var handX: Pair = (.zero, .zero), handY: Pair = (.zero, .zero), handZ: Pair = (.zero, .zero)
        var camera = SIMD4<Float>(), props = SIMD4<Float>(), book = SIMD4<Float>(), pencil: Pair = (.zero, .zero)

        init(_ pose: ClayPose, shot: Shot, size: SIMD2<Float>, time: Double, beat: Double, notes: Float) {
            // What doesn't fit the shape of the picture is left free at its sides.
            let height = max(shot.height, shot.height * Float(shot.aspectRatio) * size.y / max(size.x, 1))
            view = SIMD4(size.x, size.y, height, shot.middle)
            // Small pictures are worth four looks at each pixel, and cheap enough.
            look = SIMD4(shot == .head ? 0 : 1, shot == .desk ? 0 : notes, Float(time.truncatingRemainder(dividingBy: 3600)), size.x * size.y < 60_000 ? 2 : 1)

            let turned = simd_float3x3(simd_quatf(angle: -pose.tilt, axis: [0, 0, 1]) * simd_quatf(angle: pose.turn, axis: [0, 1, 0]) * simd_quatf(angle: pose.nod, axis: [1, 0, 0]))
            headX = SIMD4(turned.columns.0, 0)
            headY = SIMD4(turned.columns.1, 0)
            headZ = SIMD4(turned.columns.2, 0)
            // It turns on its neck, not on its middle.
            let neck = SIMD3<Float>(0, shot == .head ? -0.55 : -1.0, 0)
            let carried = SIMD3<Float>(sin(pose.lean) * 2.4, pose.lift, 0)
            headAt = SIMD4(neck + turned * -neck + carried, pose.squash)
            face = SIMD4(pose.eyes, pose.joy, 0, pose.smile)
            more = SIMD4(pose.gaze.x, pose.gaze.y, pose.mouth, Float(beat.truncatingRemainder(dividingBy: 1024)))
            body = SIMD4(pose.lean, pose.shrug, pose.lift * 0.5, 0)

            // The neck; a raised arm may be higher.
            var top = headAt.y - 0.42
            // The table is seen a little from above, from further away.
            camera = shot == .desk ? SIMD4(22, 3.9, 4.0, 2.2) : SIMD4(11, 0.35, 3.0, 2.4)
            props = SIMD4(shot == .desk ? 1 : 0, pose.leftRecord, pose.rightRecord, pose.fader)
            // Put away, the book is below the picture.
            book = SIMD4(pose.bookAt - SIMD3(0, 3.2 * (1 - pose.book), 0), pose.sway)

            for side in [Float(-1), 1] {
                let palm = side < 0 ? pose.leftPalm : pose.rightPalm
                let from = SIMD3<Float>(side * 0.80 + pose.lean * 1.2, -1.98 + pose.shrug + pose.lift * 0.5, 0)
                let (elbow, to) = Self.arm(from: from, to: side < 0 ? pose.leftHand : pose.rightHand, side: side)
                // Flat, the fingers point to the front and a little inwards; up, they point up.
                let flat = simd_normalize(SIMD3<Float>(-side * 0.35, -0.45, 1)), up = simd_normalize(SIMD3<Float>(side * 0.12 * palm, 1, 0.1))
                let raised = min(abs(palm), 1)
                var along = simd_normalize(simd_mix(flat, up, SIMD3(repeating: raised)))
                let wanted = simd_mix(SIMD3<Float>(0, 1, 0.3), SIMD3<Float>(0, 0.1, palm < 0 ? 1 : -1), SIMD3(repeating: raised))
                var back = simd_normalize(wanted - along * simd_dot(wanted, along))
                // The thumb is on the inside.
                var across = simd_cross(along, back)
                if across.x * side > 0 { across = -across }
                // Then it turns on the wrist.
                let swing = side < 0 ? pose.leftSwing : pose.rightSwing, flex = side < 0 ? pose.leftFlex : pose.rightFlex
                let right: Float = across.x < 0 ? -1 : 1, level = along
                along = along * cos(swing) + across * (right * sin(swing))
                across = across * cos(swing) - level * (right * sin(swing))
                let straight = along
                along = along * cos(flex) + back * sin(flex)
                back = back * cos(flex) - straight * sin(flex)
                func set(_ path: WritableKeyPath<Figure, Pair>, _ v: SIMD3<Float>, _ w: Float = 0) {
                    if side < 0 { self[keyPath: path].0 = SIMD4(v, w) } else { self[keyPath: path].1 = SIMD4(v, w) }
                }
                top = max(top, elbow.y + 0.55, to.y + 0.98)
                set(\.shoulder, from)
                set(\.elbow, elbow)
                set(\.wrist, to)
                set(\.handX, across, side < 0 ? pose.leftCurl : pose.rightCurl)
                set(\.handY, along)
                set(\.handZ, back)
                if side < 0 {
                    // The pencil lies in the hand, between the thumb and the first finger, and goes where it goes.
                    let grip = to + along * 0.50 + across * 0.13 - back * 0.10
                    let lies = simd_normalize(simd_mix(SIMD3<Float>(-0.42, 0.85, 0.22), SIMD3<Float>(-0.80, 0.42, 0.35), SIMD3(repeating: raised)) + across * (0.5 * pose.leftSwing))
                    pencil = (SIMD4(grip - lies * 0.34, 0), SIMD4(grip + lies * 0.80, 0.058 * simd_clamp(pose.book * 2 - 1, 0, 1)))
                }
            }
            body.w = top
        }

        /// Where the elbow is when the wrist is there, and the nearest place the wrist can really get to.
        static func arm(from: SIMD3<Float>, to: SIMD3<Float>, side: Float) -> (elbow: SIMD3<Float>, wrist: SIMD3<Float>) {
            let upper = ClayCharacterRenderer.upperArm, lower = ClayCharacterRenderer.lowerArm
            let way = to - from, far = simd_length(way)
            let reach = simd_clamp(far, abs(upper - lower) + 0.05, (upper + lower) * 0.995)
            let unit = far > 1e-4 ? way / far : SIMD3<Float>(0, -1, 0)
            let along = (upper * upper - lower * lower + reach * reach) / (2 * reach)
            // Elbows go out, a little down and back.
            let out = SIMD3<Float>(side, -0.45, -0.25)
            var bend = out - unit * simd_dot(out, unit)
            bend = simd_length(bend) > 1e-4 ? simd_normalize(bend) : SIMD3(0, 0, -1)
            return (from + unit * along + bend * max(upper * upper - along * along, 0).squareRoot(), from + unit * reach)
        }
    }
    static let upperArm: Float = 1.15, lowerArm: Float = 1.2

    @MainActor static func shared() async -> ClayCharacterRenderer? { await making.value }
    @MainActor private static let making = Task.detached(priority: .userInitiated) { () -> ClayCharacterRenderer? in
        guard let device = MTLCreateSystemDefaultDevice() else { return nil }
        return try? ClayCharacterRenderer(device: device)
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
        d.vertexFunction = library.makeFunction(name: "characterVertex")
        d.fragmentFunction = library.makeFunction(name: "characterFragment")
        d.colorAttachments[0].pixelFormat = Self.pixel
        pipeline = try device.makeRenderPipelineState(descriptor: d)
    }

    /// One picture of it, for where nothing can move.
    @MainActor static func still(_ mood: ClayMood, shot: Shot, height: Int, notes: Bool) -> CGImage? {
        let size = (Int(Double(height) * shot.aspectRatio), height)
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: pixel, width: size.0, height: size.1, mipmapped: false)
        d.usage = .renderTarget
        guard let renderer = stills, let picture = renderer.device.makeTexture(descriptor: d),
              let bytes = renderer.device.makeBuffer(length: size.0 * size.1 * 4), let buffer = renderer.queue.makeCommandBuffer() else { return nil }
        renderer.draw(.init(mood.pose(time: 1, beat: 1), shot: shot, size: SIMD2(Float(size.0), Float(size.1)), time: 1, beat: 1,
                            notes: notes && mood != .resting ? 1 : 0), onto: picture, in: buffer)
        guard let copy = buffer.makeBlitCommandEncoder() else { return nil }
        copy.copy(from: picture, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(), sourceSize: MTLSize(width: size.0, height: size.1, depth: 1),
                  to: bytes, destinationOffset: 0, destinationBytesPerRow: size.0 * 4, destinationBytesPerImage: size.0 * size.1 * 4)
        copy.endEncoding()
        buffer.commit()
        buffer.waitUntilCompleted()
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let data = CGDataProvider(data: Data(bytes: bytes.contents(), count: bytes.length) as CFData) else { return nil }
        let layout = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue).union(.byteOrder32Little)
        return CGImage(width: size.0, height: size.1, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: size.0 * 4, space: space,
                       bitmapInfo: layout, provider: data, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
    @MainActor private static let stills = MTLCreateSystemDefaultDevice().flatMap { try? ClayCharacterRenderer(device: $0) }

    /// Onto a clear ground; the colours come multiplied with how much they cover.
    func draw(_ figure: Figure, onto picture: MTLTexture, in buffer: MTLCommandBuffer) {
        let pass = MTLRenderPassDescriptor(), color = pass.colorAttachments[0]!
        color.texture = picture
        color.loadAction = .dontCare
        color.storeAction = .store
        guard let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        var figure = figure
        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentBytes(&figure, length: MemoryLayout<Figure>.stride, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
    }
}
