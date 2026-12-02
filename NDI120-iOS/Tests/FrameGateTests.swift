import XCTest
@testable import NDI120

final class FrameGateTests: XCTestCase {
    func test60FPSInputIsNeverInventedInto120() {
        var gate = FrameGate()
        let accepted = (0..<600).filter { gate.accepts(timestamp: Double($0) / 60, fps: 120) }
        XCTAssertEqual(accepted.count, 600)
    }

    func test120To60DropsEveryOtherFrame() {
        var gate = FrameGate()
        let count = (0..<1200).filter { gate.accepts(timestamp: Double($0) / 120, fps: 60) }.count
        XCTAssertEqual(count, 600)
    }

    func test119Point88IsNotHalvedByThresholdJitter() {
        var gate = FrameGate()
        let count = (0..<12000).filter {
            gate.accepts(timestamp: Double($0) / 119.88, fps: 120)
        }.count
        XCTAssertEqual(count, 12000)
    }

    func testDuplicatePTSAndNonFinitePTSRejected() {
        var gate = FrameGate()
        XCTAssertTrue(gate.accepts(timestamp: 10, fps: 120))
        XCTAssertFalse(gate.accepts(timestamp: 10, fps: 120))
        XCTAssertFalse(gate.accepts(timestamp: .nan, fps: 120))
        XCTAssertFalse(gate.accepts(timestamp: .infinity, fps: 120))
    }

    func testLandscapeAndPortraitStayEvenAndWithinLimit() {
        let portrait = VideoDimensions.fit(width: 1290, height: 2796, longEdge: 1280)
        XCTAssertEqual(portrait.height, 1280)
        XCTAssertEqual(portrait.width % 2, 0)
        let landscape = VideoDimensions.fit(width: 2796, height: 1290, longEdge: 1920)
        XCTAssertEqual(landscape.width, 1920)
        XCTAssertEqual(landscape.height % 2, 0)
    }

    func testInvalidConfigurationFails() {
        var configuration = StreamConfiguration()
        configuration.sourceName = "bad/name"
        XCTAssertThrowsError(try configuration.validated())
    }
}
