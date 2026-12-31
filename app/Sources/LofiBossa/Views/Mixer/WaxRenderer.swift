import Foundation
import Metal
import simd

/// Draws bodies of wax: a ball whose surface the sound pushes in and out, lit by a window. The
/// shader is compiled when the first pad opens, as the project has no Metal build step.
final class WaxRenderer: @unchecked Sendable {
    /// A try: what the bodies are made of. `-lfb.clay 1` or `2` at launch shows it in the app.
    enum Look: Int32 { case wax, softClay, handClay }
    nonisolated(unsafe) static var look = Look(rawValue: Int32(UserDefaults.standard.integer(forKey: "lfb.clay"))) ?? .wax

    static let wavePoints = 48
    static let rings = 6

    /// One body as the shader reads it: only groups of four, so both sides agree on the layout.
    struct Body {
        var place = SIMD4<Float>()     // center x, y and radius in points; time
        var skin = SIMD4<Float>()      // spikes, point, grain, folds
        var form = SIMD4<Float>()      // sag, width, shimmer, dullness
        var life = SIMD4<Float>()      // level, how much of the wave shows, presence (0 faint, 1 whole), size
        var pull = SIMD4<Float>()      // speed x, y; turn; seed
        var wax = SIMD4<Float>()
        var deep = SIMD4<Float>()
        var wave: (SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>,
                   SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>)
            = (.zero, .zero, .zero, .zero, .zero, .zero, .zero, .zero, .zero, .zero, .zero, .zero)

        mutating func setWave(_ points: [Double]) {
            withUnsafeMutableBytes(of: &wave) { raw in
                let to = raw.bindMemory(to: Float.self)
                for i in 0..<min(points.count, WaxRenderer.wavePoints) { to[i] = Float(points[i]) }
            }
        }
    }
    struct Scene {
        var size = SIMD4<Float>()      // width and height in points, pixels per point
        var ground = SIMD4<Float>()
        var middle = SIMD4<Float>()    // where the rings start: x, y, radius; how strong they are
        var ink = SIMD4<Float>()
    }

    /// Made once for each quality, off the main thread, by the first one to ask; nil without a
    /// graphics chip.
    @MainActor static func shared(_ quality: WaxQuality) async -> WaxRenderer? {
        let making = making[quality] ?? Task.detached(priority: .userInitiated) {
            guard let device = MTLCreateSystemDefaultDevice() else { return nil }
            return try? WaxRenderer(device: device, quality: quality)
        }
        self.making[quality] = making
        return await making.value
    }
    @MainActor private static var making: [WaxQuality: Task<WaxRenderer?, Never>] = [:]

    let quality: WaxQuality
    let samples: Int
    let device: MTLDevice
    let queue: MTLCommandQueue
    private let ground: MTLRenderPipelineState
    private let bodies: MTLRenderPipelineState
    private let depth: MTLDepthStencilState
    private let flat: MTLDepthStencilState
    private let fine: Ball
    private let coarse: Ball

    /// A ball as a grid of turns and heights.
    private struct Ball {
        let points: MTLBuffer
        let order: MTLBuffer
        let count: Int

        init?(device: MTLDevice, turns: Int, rows: Int) {
            var points: [SIMD4<Float>] = [], triangles: [UInt32] = []
            for row in 0...rows {
                let up = Float(row) / Float(rows) * .pi
                for turn in 0...turns {
                    let a = Float(turn) / Float(turns) * 2 * .pi
                    points.append(SIMD4(sin(up) * cos(a), cos(up), sin(up) * sin(a), 0))
                }
            }
            let line = UInt32(turns + 1)
            for row in 0..<UInt32(rows) {
                for turn in 0..<UInt32(turns) {
                    let a = row * line + turn
                    triangles += [a, a + line, a + 1, a + 1, a + line, a + line + 1]
                }
            }
            guard let points = device.makeBuffer(bytes: points, length: points.count * 16),
                  let order = device.makeBuffer(bytes: triangles, length: triangles.count * 4) else { return nil }
            self.points = points
            self.order = order
            count = triangles.count
        }
    }

    static let pixel = MTLPixelFormat.bgra8Unorm
    static let depthPixel = MTLPixelFormat.depth32Float

    init?(device: MTLDevice, quality: WaxQuality) throws {
        guard let queue = device.makeCommandQueue() else { return nil }
        self.device = device
        self.quality = quality
        let samples = quality.samples(on: device)
        self.samples = samples
        self.queue = queue
        let library = try device.makeLibrary(source: Self.source, options: nil)
        let constants = MTLFunctionConstantValues()
        var everyPixel = quality.shadesEveryPixel
        constants.setConstantValue(&everyPixel, type: .bool, index: 0)
        var look = Self.look.rawValue
        constants.setConstantValue(&look, type: .int, index: 1)
        func pipeline(_ vertex: String, _ fragment: String) throws -> MTLRenderPipelineState {
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = try library.makeFunction(name: vertex, constantValues: constants)
            d.fragmentFunction = try library.makeFunction(name: fragment, constantValues: constants)
            d.rasterSampleCount = samples
            d.depthAttachmentPixelFormat = Self.depthPixel
            let color = d.colorAttachments[0]!
            color.pixelFormat = Self.pixel
            return try device.makeRenderPipelineState(descriptor: d)
        }
        ground = try pipeline("groundVertex", "groundFragment")
        bodies = try pipeline("waxVertex", "waxFragment")
        func depthState(_ compare: MTLCompareFunction, writes: Bool) -> MTLDepthStencilState? {
            let d = MTLDepthStencilDescriptor()
            d.depthCompareFunction = compare
            d.isDepthWriteEnabled = writes
            return device.makeDepthStencilState(descriptor: d)
        }
        guard let depth = depthState(.less, writes: true), let flat = depthState(.always, writes: false),
              let fine = Ball(device: device, turns: quality.fine.0, rows: quality.fine.1), let coarse = Ball(device: device, turns: quality.coarse.0, rows: quality.coarse.1) else { return nil }
        self.depth = depth
        self.flat = flat
        self.fine = fine
        self.coarse = coarse
    }

    /// `rings`: the waves going out, the newest first, `wavePoints` each.
    func draw(_ scene: Scene, rings: [Float], bodies all: [Body], with encoder: MTLRenderCommandEncoder) {
        var scene = scene
        encoder.setFragmentBytes(&scene, length: MemoryLayout<Scene>.stride, index: 0)
        encoder.setVertexBytes(&scene, length: MemoryLayout<Scene>.stride, index: 0)
        encoder.setFragmentBytes(rings, length: rings.count * 4, index: 1)
        encoder.setFragmentBytes(all, length: all.count * MemoryLayout<Body>.stride, index: 2)
        var number = UInt32(all.count)
        encoder.setFragmentBytes(&number, length: 4, index: 3)
        encoder.setDepthStencilState(flat)
        encoder.setRenderPipelineState(ground)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.setDepthStencilState(depth)
        encoder.setRenderPipelineState(bodies)
        encoder.setVertexBytes(all, length: all.count * MemoryLayout<Body>.stride, index: 2)
        // The last one is the big one; the small ones need fewer points.
        for (ball, from, number) in [(coarse, 0, all.count - 1), (fine, all.count - 1, 1)] where number > 0 {
            var from = UInt32(from)
            encoder.setVertexBuffer(ball.points, offset: 0, index: 1)
            encoder.setVertexBytes(&from, length: 4, index: 3)
            encoder.drawIndexedPrimitives(type: .triangle, indexCount: ball.count, indexType: .uint32, indexBuffer: ball.order,
                                          indexBufferOffset: 0, instanceCount: number)
        }
    }
}

/// What a view draws its wax through: the smoothed picture and the depths behind the one on screen.
/// They are measured from that one, frame by frame, so they always fit it: also in the frame in
/// which the view changes its size, its resolution or its version of the wax.
struct WaxSurface {
    private var smooth: MTLTexture?
    private var depth: MTLTexture?

    mutating func pass(onto picture: MTLTexture, for renderer: WaxRenderer, ground: MTLClearColor) -> MTLRenderPassDescriptor? {
        if smooth?.width != picture.width || smooth?.height != picture.height || smooth?.sampleCount != renderer.samples {
            func texture(_ format: MTLPixelFormat) -> MTLTexture? {
                let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: picture.width, height: picture.height, mipmapped: false)
                d.textureType = .type2DMultisample
                d.sampleCount = renderer.samples
                d.usage = .renderTarget
                // Only needed while drawing; Apple's own chips then need no memory for them.
                d.storageMode = renderer.device.supportsFamily(.apple2) ? .memoryless : .private
                return renderer.device.makeTexture(descriptor: d)
            }
            smooth = texture(WaxRenderer.pixel)
            depth = texture(WaxRenderer.depthPixel)
        }
        guard let smooth, let depth else { return nil }
        let pass = MTLRenderPassDescriptor(), color = pass.colorAttachments[0]!
        color.texture = smooth
        color.resolveTexture = picture
        color.loadAction = .clear
        color.storeAction = .multisampleResolve
        color.clearColor = ground
        pass.depthAttachment.texture = depth
        pass.depthAttachment.loadAction = .clear
        pass.depthAttachment.storeAction = .dontCare
        pass.depthAttachment.clearDepth = 1
        return pass
    }
}
