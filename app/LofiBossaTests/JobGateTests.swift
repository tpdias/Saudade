import XCTest
@testable import LofiBossa

/// `JobGate` keeps model jobs from overlapping: two songs writing at once must take turns on
/// a model's one cache (overlapping them crashed the app).
@MainActor
final class JobGateTests: XCTestCase {
    func testJobsNeverOverlapAndRunInOrder() async throws {
        let gate = JobGate()
        var running = 0, maxRunning = 0
        var order: [Int] = []
        try await withThrowingTaskGroup(of: Void.self) { group in
            for i in 0..<5 {
                group.addTask { @MainActor in
                    try await gate.run {
                        running += 1
                        maxRunning = max(maxRunning, running)
                        order.append(i)
                        try await Task.sleep(for: .milliseconds(10))
                        running -= 1
                    }
                }
                await Task.yield()   // queue them in order
            }
            try await group.waitForAll()
        }
        XCTAssertEqual(maxRunning, 1)
        XCTAssertEqual(order, [0, 1, 2, 3, 4])
    }

    func testAFailingJobLetsTheNextOneRun() async throws {
        struct Boom: Error {}
        let gate = JobGate()
        do {
            try await gate.run { throw Boom() }
            XCTFail("expected the job's error")
        } catch is Boom {}
        let value = try await gate.run { 7 }
        XCTAssertEqual(value, 7)
    }

    func testProblemsSpeakToThePerson() {
        for problem in [GeneratorProblem.notInBuild, .needsNewerSystem, .unsupportedDevice, .couldNotLoad, .writingFailed] {
            XCTAssertFalse(problem.message.isEmpty)
            XCTAssertFalse(problem.message.contains(".aimodel"))   // no file names or jargon
            XCTAssertEqual(problem.errorDescription, problem.message)
        }
    }
}
