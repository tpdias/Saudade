import Metal
import simd
import XCTest
@testable import LofiBossa

/// The clay character: its moods are worked out, so they must hold at any moment.
final class ClayCharacterTests: XCTestCase {
    private typealias Renderer = ClayCharacterRenderer

    func testAPoseGrowsOutOfTheLast() {
        let from = ClayMood.vibing.pose(time: 3, beat: 5.2), to = ClayMood.waving.pose(time: 3, beat: 5.2)
        XCTAssertEqual(from.mixed(with: to, 0), from)
        let there = from.mixed(with: to, 1)
        XCTAssertEqual(there.mouth, to.mouth, accuracy: 0.001)
        XCTAssertEqual(there.rightCurl, to.rightCurl, accuracy: 0.001)
        XCTAssertLessThan(simd_distance(there.rightHand, to.rightHand), 0.001)
        XCTAssertEqual(from.mixed(with: to, 0.5).tilt, (from.tilt + to.tilt) / 2, accuracy: 0.001)
    }

    func testItDipsOnTheBeatAndSwaysOverFour() {
        func nod(_ beat: Double) -> Float { ClayMood.vibing.pose(time: 0, beat: beat).nod }
        for beat in [4.0, 5, 6] {
            XCTAssertGreaterThan(nod(beat + 0.12), nod(beat) + 0.04)
            XCTAssertGreaterThan(nod(beat + 0.12), nod(beat + 0.9) + 0.04)
        }
        XCTAssertGreaterThan(ClayMood.vibing.pose(time: 0, beat: 1).tilt, 0.1)
        XCTAssertLessThan(ClayMood.vibing.pose(time: 0, beat: 3).tilt, -0.1)
    }

    func testItBlinksShortlyAndNotTooOften() {
        let shut = stride(from: 0.0, to: 68, by: 0.01).map { ClayMood.blink($0) }
        XCTAssertTrue(shut.allSatisfy { (0...1).contains($0) })
        let share = Double(shut.filter { $0 > 0.5 }.count) / Double(shut.count)
        XCTAssertGreaterThan(share, 0.01)
        XCTAssertLessThan(share, 0.08)
    }

    /// Also where a mood starts over.
    func testNoHandEverJumps() {
        for mood in ClayMood.allCases {
            var last = mood.pose(time: 0, beat: 0)
            for frame in 1...(60 * 40) {
                let time = Double(frame) / 60, pose = mood.pose(time: time, beat: time * 1.4)
                XCTAssertLessThan(simd_distance(pose.leftHand, last.leftHand), 0.14, "\(mood) at \(time)")
                XCTAssertLessThan(simd_distance(pose.rightHand, last.rightHand), 0.14, "\(mood) at \(time)")
                XCTAssertLessThan(abs(pose.tilt - last.tilt) + abs(pose.nod - last.nod), 0.08, "\(mood) at \(time)")
                last = pose
            }
        }
    }

    /// Each recording has its live version, about as wide for its height, so it fits where that was.
    @MainActor func testTheLiveOnesFitWhereTheRecordingsWere() throws {
        for (art, wide) in [(CharacterArt.dj, 437.0 / 347), (.vibing, 240.0 / 185), (.thinking, 240.0 / 248)] {
            XCTAssertEqual(art.shot.aspectRatio, wide, accuracy: 0.1)
            let still = try XCTUnwrap(ClayCharacterRenderer.still(art.mood, shot: art.shot, height: 80, notes: true))
            XCTAssertEqual(still.height, 80)
        }
    }

    func testTheArmsKeepTheirLength() {
        let from = SIMD3<Float>(0.8, -2, 0)
        // Near, far out of reach, and on the shoulder itself.
        for to in [SIMD3<Float>(0.9, -3, 1.2), SIMD3(9, 9, 9), from] {
            let arm = Renderer.Figure.arm(from: from, to: to, side: 1)
            XCTAssertEqual(simd_distance(from, arm.elbow), Renderer.upperArm, accuracy: 0.01)
            XCTAssertEqual(simd_distance(arm.elbow, arm.wrist), Renderer.lowerArm, accuracy: 0.01)
        }
    }

    /// Every mood draws, with something in the middle and nothing in the corners.
    func testEveryMoodIsDrawnOnAClearGround() throws {
        let renderer = try XCTUnwrap(Renderer(device: XCTUnwrap(MTLCreateSystemDefaultDevice())))
        let side = 96
        for shot in [Renderer.Shot.head, .bust, .desk] {
            for mood in ClayMood.allCases {
                let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: Renderer.pixel, width: side, height: side, mipmapped: false)
                d.usage = .renderTarget
                d.storageMode = .shared
                let picture = try XCTUnwrap(renderer.device.makeTexture(descriptor: d)), buffer = try XCTUnwrap(renderer.queue.makeCommandBuffer())
                renderer.draw(.init(mood.pose(time: 2, beat: 3), shot: shot, size: SIMD2(Float(side), Float(side)), time: 2, beat: 3, notes: 0), onto: picture, in: buffer)
                buffer.commit()
                buffer.waitUntilCompleted()
                XCTAssertNil(buffer.error)
                var pixels = [UInt8](repeating: 0, count: side * side * 4)
                picture.getBytes(&pixels, bytesPerRow: side * 4, from: MTLRegionMake2D(0, 0, side, side), mipmapLevel: 0)
                XCTAssertEqual(pixels[3], 0, "\(mood)")
                XCTAssertEqual(pixels[(side / 2 * side + side / 2) * 4 + 3], 255, "\(mood)")
            }
        }
    }
}
