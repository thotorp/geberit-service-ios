import XCTest
@testable import ToiletKit

final class LidCalibrationTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    func testThePositionAfterItWaitsForTheOwner() {
        var calibration = LidCalibration(before: 9, at: start)
        calibration.read(9, at: start.addingTimeInterval(20))
        XCTAssertNil(calibration.after, "the lid can still be moving")
        calibration.confirm()
        calibration.read(8, at: start.addingTimeInterval(40))
        XCTAssertEqual(calibration.before, 9)
        XCTAssertEqual(calibration.after, 8)
        XCTAssertFalse(calibration.isWaiting)
        calibration.read(12, at: start.addingTimeInterval(60))
        XCTAssertEqual(calibration.after, 8, "only the first one")
    }

    func testItEndsByItselfInTime() {
        var calibration = LidCalibration(before: nil, at: start)
        calibration.read(7, at: start.addingTimeInterval(LidCalibration.settleTime - 1))
        XCTAssertTrue(calibration.isWaiting)
        calibration.read(7, at: start.addingTimeInterval(LidCalibration.settleTime))
        XCTAssertNil(calibration.before)
        XCTAssertEqual(calibration.after, 7)
    }

    func testHowLongTheLidMayStillMove() {
        var calibration = LidCalibration(before: 9, at: start)
        XCTAssertEqual(calibration.timeLeft(at: start.addingTimeInterval(60)), LidCalibration.settleTime - 60)
        XCTAssertNil(calibration.timeLeft(at: start.addingTimeInterval(LidCalibration.settleTime)))
        calibration.confirm()
        XCTAssertNil(calibration.timeLeft(at: start.addingTimeInterval(60)))
        calibration = LidCalibration(before: 9, at: start)
        calibration.positionWasChosen()
        XCTAssertNil(calibration.timeLeft(at: start))
    }

    func testAPositionChosenByHandIsNotFromTheCalibration() {
        var calibration = LidCalibration(before: 9, at: start)
        calibration.positionWasChosen()
        calibration.confirm()
        calibration.read(11, at: start.addingTimeInterval(600))
        XCTAssertNil(calibration.after)
        XCTAssertFalse(calibration.isWaiting)
    }

    func testItCanBeKept() throws {
        var calibration = LidCalibration(before: 9, at: start)
        calibration.confirm()
        let kept = try JSONDecoder().decode(LidCalibration.self, from: JSONEncoder().encode(calibration))
        XCTAssertEqual(kept, calibration)
        calibration.read(8, at: start)
        XCTAssertNotEqual(kept, calibration)
    }
}
