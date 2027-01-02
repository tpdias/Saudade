import Metal
import simd
import XCTest
@testable import LofiBossa

/// The clay record of the icon and the opening.
final class ClayRecordTests: XCTestCase {
    private typealias Pose = ClayRecordRenderer.Pose

    func testTheOpeningStartsFromNothingAndSettles() {
        XCTAssertLessThan(Pose.opening(at: 0).size, 0.05)
        XCTAssertEqual(Pose.opening(at: 0).bars, .zero)
        for time in stride(from: 2.0, to: 6, by: 0.05) {
            let pose = Pose.opening(at: time)
            XCTAssertEqual(pose.size, 1, accuracy: 0.01)
            XCTAssertEqual(pose.squash, 0, accuracy: 0.01)
            XCTAssertLessThan(abs(pose.back) + abs(pose.aside), 0.6)
            XCTAssertTrue((0..<4).allSatisfy { (0.5...1.1).contains(pose.bars[$0]) }, "\(pose.bars) at \(time)")
        }
    }

    func testItsBarsComeUpOneByOne() {
        let bars = Pose.opening(at: 0.6).bars
        XCTAssertGreaterThan(bars[0], bars[1])
        XCTAssertGreaterThan(bars[1], bars[2])
        XCTAssertEqual(bars[3], 0)
    }

    func testItNeverJumpsAndAlwaysTurnsTheSameWay() {
        var last = Pose.opening(at: 0)
        for frame in 1...600 {
            let pose = Pose.opening(at: Double(frame) / 60)
            XCTAssertGreaterThan(pose.turn, last.turn)
            XCTAssertLessThan(pose.turn - last.turn, 0.2)
            XCTAssertLessThan(abs(pose.size - last.size), 0.08)
            XCTAssertLessThan(simd_reduce_max(abs(pose.bars - last.bars)), 0.16)
            last = pose
        }
    }

    func testItMeltsFromWhereItWasAndIsGoneAtTheEnd() throws {
        let start = Pose.melting(0, from: 2.5)
        XCTAssertEqual(start, Pose.opening(at: 2.5))
        XCTAssertEqual(Pose.melting(Pose.meltTime, from: 2.5).melt, 1)
        XCTAssertEqual(Pose.melting(9, from: 2.5).melt, 1)
        let device = try XCTUnwrap(MTLCreateSystemDefaultDevice()), renderer = try XCTUnwrap(ClayRecordRenderer(device: device))
        let still = try XCTUnwrap(renderer.still(.melting(Pose.meltTime, from: 2.5), on: .clear, side: 64))
        let data = try XCTUnwrap(still.dataProvider?.data as Data?)
        XCTAssertTrue(data.allSatisfy { $0 == 0 })
    }

    /// The stage covers everything until it melts, and nothing once it has.
    func testTheStageRunsAllTheWayDown() {
        for x in stride(from: -700.0, through: 700, by: 10) {
            XCTAssertEqual(MeltingEdge.top(at: x, 0, height: 900), 0)
            XCTAssertGreaterThanOrEqual(MeltingEdge.top(at: x, 1, height: 900), 900)
            XCTAssertLessThan(MeltingEdge.top(at: x, 0.4, height: 900), MeltingEdge.top(at: x, 0.6, height: 900))
        }
    }

    /// The shader is compiled while the app runs, so only drawing shows that it is right.
    func testItIsDrawnInTheMiddleOnAClearGround() throws {
        let device = try XCTUnwrap(MTLCreateSystemDefaultDevice()), renderer = try XCTUnwrap(ClayRecordRenderer(device: device))
        let side = 64, still = try XCTUnwrap(renderer.still(.resting, on: .clear, side: side))
        let data = try XCTUnwrap(still.dataProvider?.data as Data?)
        func cover(_ x: Int, _ y: Int) -> UInt8 { data[(y * side + x) * 4 + 3] }
        XCTAssertEqual(cover(side / 2, side / 2), 255)
        XCTAssertEqual(cover(0, 0), 0)
        XCTAssertEqual(cover(side - 1, side - 1), 0)
    }
}
