import Metal
import XCTest
@testable import LofiBossa

/// The wax of the Mixer: what a sound looks like, and how heavy it may be on a device.
final class WaxTests: XCTestCase {
    private func body(_ values: [SoundControl: Double]) -> WaxBody {
        var sound = SoundValues()
        for (control, value) in values { sound[control] = value }
        return WaxBody(sound)
    }

    func testARoundWaveIsSmoothAndASharpOneGrowsSpikes() {
        XCTAssertEqual(WaxBody(SoundValues()).spikes, 0)
        XCTAssertEqual(body([.blend: 1]).spikes, 0)
        var last: Float = 0
        for shape in [0.25, 0.5, 0.75, 1] {
            let spikes = body([.blend: 1, .shape: shape]).spikes
            XCTAssertGreaterThan(spikes, last)
            last = spikes
        }
        XCTAssertEqual(body([.blend: 0, .shape: 1]).spikes, 0, "without a wave blended in there is nothing sharp to hear")
    }

    func testEveryControlOfTheSoundShows() {
        let plain = body([.blend: 0.5, .shape: 0.5])
        let changes: [(SoundControl, Double)] = [(.octave, 1), (.thickness, 1), (.low, 9), (.middle, 9), (.high, 9), (.start, 1), (.fade, 1),
                                 (.punch, 1), (.shimmer, 1), (.tremble, 1), (.width, 1)]
        for (control, value) in changes {
            XCTAssertFalse(body([.blend: 0.5, .shape: 0.5, control: value]).isNear(plain), "\(control)")
        }
    }

    func testAnotherSoundGrowsOutOfTheLast() {
        let from = WaxBody(SoundValues()), to = body([.blend: 1, .shape: 1])
        XCTAssertEqual(from.mixed(with: to, 0), from)
        XCTAssertTrue(from.mixed(with: to, 1).isNear(to))
        XCTAssertEqual(from.mixed(with: to, 0.5).spikes, to.spikes / 2, accuracy: 0.001)
    }

    func testOlderDevicesGetALighterVersion() {
        XCTAssertEqual(WaxQuality.best(isMac: true, family: 7), .full)
        XCTAssertEqual(WaxQuality.best(isMac: true, family: 0), .light)
        XCTAssertEqual([6, 7, 8, 9].map { WaxQuality.best(isMac: false, family: $0) }, [.least, .light, .light, .full])
    }

    func testItGetsLighterWhenTheDeviceNeedsItsStrength() {
        func now(_ best: WaxQuality, hot: Bool = false, saves: Bool = false, writes: Bool = false) -> WaxQuality {
            WaxQuality.now(best: best, isHot: hot, savesPower: saves, isWriting: writes)
        }
        XCTAssertEqual(now(.full), .full)
        XCTAssertEqual(now(.full, writes: true), .light)
        XCTAssertEqual(now(.light, saves: true), .least)
        XCTAssertEqual(now(.full, hot: true), .least)
        XCTAssertEqual(now(.least, saves: true, writes: true), .least)
    }

    func testTheEffectsSettingMakesItLighterAndCoarser() {
        func now(_ best: WaxQuality, _ effects: NoteEffectsMode) -> WaxQuality {
            WaxQuality.now(best: best, effects: effects, isHot: false, savesPower: false, isWriting: false)
        }
        XCTAssertEqual(NoteEffectsMode.allCases.map { now(.full, $0) }, [.full, .light, .least])
        XCTAssertEqual(now(.least, .subtle), .least, "never heavier than the device can bear")
        XCTAssertEqual(NoteEffectsMode.allCases.map(\.resolution), [1, 0.75, 2.0 / 3])
    }

    func testOnlyLastingSlownessMakesItLighter() {
        var pace = WaxPace()
        let frames = WaxQuality.light.framesPerSecond * 2
        for i in 0..<frames { XCTAssertFalse(pace.isTooSlow(i < 5 ? 90 : 2, for: .light), "a hiccup") }
        let answers = (0..<frames).map { _ in pace.isTooSlow(30, for: .light) }
        XCTAssertEqual(answers.filter { $0 }.count, 1)
        XCTAssertFalse((0..<200).contains { _ in pace.isTooSlow(90, for: .least) }, "there is nothing below")
    }

    func testEveryVersionCanBeDrawn() throws {
        let device = try XCTUnwrap(MTLCreateSystemDefaultDevice())
        for quality in WaxQuality.allCases {
            XCTAssertNotNil(try WaxRenderer(device: device, quality: quality), "\(quality)")
        }
    }

    /// The page opens, is resized and changes its version of the wax: each frame must fit the picture
    /// it goes to. The test plans turn on Metal's checks, which stop the app when one doesn't.
    @MainActor func testEveryFrameFitsThePictureItGoesTo() throws {
        let device = try XCTUnwrap(MTLCreateSystemDefaultDevice())
        var surface = WaxSurface()
        for quality in WaxQuality.allCases {
            let renderer = try XCTUnwrap(WaxRenderer(device: device, quality: quality))
            for (width, height) in [(1, 1), (300, 180), (301, 180), (120, 400)] {
                let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: WaxRenderer.pixel, width: width, height: height, mipmapped: false)
                d.usage = .renderTarget
                let picture = try XCTUnwrap(device.makeTexture(descriptor: d))
                let pass = try XCTUnwrap(surface.pass(onto: picture, for: renderer, ground: MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)))
                let smooth = try XCTUnwrap(pass.colorAttachments[0].texture), depth = try XCTUnwrap(pass.depthAttachment.texture)
                for texture in [smooth, depth] {
                    XCTAssertEqual([texture.width, texture.height, texture.sampleCount], [width, height, renderer.samples])
                }
                let buffer = try XCTUnwrap(renderer.queue.makeCommandBuffer())
                let encoder = try XCTUnwrap(buffer.makeRenderCommandEncoder(descriptor: pass))
                var scene = WaxRenderer.Scene(), body = WaxRenderer.Body()
                scene.size = SIMD4(Float(width), Float(height), 1, 0)
                scene.middle = SIMD4(Float(width) / 2, Float(height) / 2, 20, 0.5)
                body.place = SIMD4(Float(width) / 2, Float(height) / 2, 20, 0)
                body.life = SIMD4(0, 1, 1, 1)
                renderer.draw(scene, rings: [Float](repeating: 0, count: WaxRenderer.rings * WaxRenderer.wavePoints), bodies: [body, body], with: encoder)
                encoder.endEncoding()
                buffer.commit()
                buffer.waitUntilCompleted()
                XCTAssertNil(buffer.error)
            }
        }
    }
}
