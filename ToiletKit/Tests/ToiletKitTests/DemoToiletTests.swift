import XCTest
@testable import ToiletKit

final class DemoToiletTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)
    private lazy var toilet = DemoToilet(now: start)

    private func ask(_ request: any ToiletRequest, after seconds: TimeInterval = 0) throws -> [UInt8] {
        try toilet.answer(request, at: start.addingTimeInterval(seconds))
    }
    private func give(_ command: Command, after seconds: TimeInterval = 0) throws {
        _ = try ask(WriteRequest.command(command), after: seconds)
    }
    private func status(after seconds: TimeInterval = 0) throws -> ToiletStatus {
        try ToiletStatus(answer: ask(ReadRequest.status, after: seconds))
    }

    func testEveryReadingHasTheFormOfARealToilet() throws {
        let identification = try Identification(answer: ask(ReadRequest.identification))
        XCTAssertEqual(ToiletModel(articleNumber: identification.articleNumber), .meraComfort)
        XCTAssertEqual(identification.serialNumber, "HB0000EU000000")
        XCTAssertEqual(try FirmwareVersions(answer: ask(ReadRequest.firmware)).mainRelease, 30)
        XCTAssertEqual(try ask(ReadRequest.commissioningDate).count, 10)
        XCTAssertEqual(try DescalingFigures(answer: ask(ReadRequest.descaling)).numberOfDescalings, 4)
        XCTAssertEqual(try FilterFigures(answer: ask(ReadRequest.filter)).daysUntilChange, 203)
        XCTAssertEqual(try StoredPositions(answer: ask(ReadRequest.positions)).lid, 9)
        XCTAssertEqual(try ToiletClock.secondsAhead(answer: ask(ReadRequest.clock), now: start), 0)
        XCTAssertEqual(try ToiletClock.secondsAhead(listAnswer: ask(ReadRequest.clockInList), now: start), 0)
        XCTAssertEqual(try Registration(answer: ask(ReadRequest.registration)), .privateUse)
        for index in 0..<ReadRequest.counterCount {
            XCTAssertNoThrow(try Counter.value(answer: ask(XCTUnwrap(ReadRequest.counter(index)))))
        }
        for use in UseDurations.Use.allCases {
            XCTAssertNotNil(UseDurations(answer: try ask(ReadRequest.durations(use))).average)
        }
        let faults = try History.errors(answer: ask(XCTUnwrap(ReadRequest.errorHistory(page: 0))))
        XCTAssertEqual(faults.events.count, 5)
        XCTAssertTrue(faults.isLast)
        for kind in DescalingEvent.Kind.allCases {
            let page = try History.descalings(answer: ask(XCTUnwrap(ReadRequest.descalingHistory(kind, page: 0))), kind: kind)
            XCTAssertEqual(page.events.count, 4)
            XCTAssertTrue(page.isLast)
        }
    }

    func testSettingsAreStoredForEachProfile() throws {
        for setting in ToiletModel.meraComfort.settings(mainRelease: 30) {
            XCTAssertNoThrow(try setting.value(answer: ask(ReadRequest.setting(setting))), "\(setting)")
        }
        let pressure = Setting.profile(.analPressure)
        for request in try XCTUnwrap(WriteRequest.setting(pressure, of: .two, to: 4)) { _ = try ask(request) }
        XCTAssertEqual(try pressure.value(answer: ask(ReadRequest.setting(pressure, of: .two))), 4)
        XCTAssertEqual(try pressure.value(answer: ask(ReadRequest.setting(pressure, of: .one))), 2)
        let colour = Setting.common(.lightColour)
        for request in try XCTUnwrap(WriteRequest.setting(colour, to: 6)) { _ = try ask(request) }
        XCTAssertEqual(try colour.value(answer: ask(ReadRequest.setting(colour))), 6)
        // What a Mera Comfort does not have.
        XCTAssertThrowsError(try ask(ReadRequest.setting(.profile(.seatHeating))))
        XCTAssertThrowsError(try ask(ReadRequest.setting(.lightWindow(.firstStart))))
    }

    func testAVisit() throws {
        try give(.toggleAnalShower)
        XCTAssertFalse(try status().isBusy, "nobody is seated")
        toilet.isSeated = true
        try give(.toggleAnalShower)
        XCTAssertTrue(try status(after: 10).analShower)
        try give(.toggleDryer, after: 11)
        XCTAssertFalse(try status(after: 12).analShower)
        XCTAssertTrue(try status(after: 12).dryer)
        try give(.stop, after: 13)
        XCTAssertFalse(try status(after: 13).isBusy)
        try give(.toggleLadyShower, after: 14)
        XCTAssertFalse(try status(after: 60).isBusy, "ends by itself")
        let water = Setting.profile(.waterTemperature)
        _ = try ask(XCTUnwrap(WriteRequest.session(.waterTemperature, to: 5)))
        XCTAssertEqual(try water.value(answer: ask(ReadRequest.session(.waterTemperature))), 5)
        XCTAssertEqual(try water.value(answer: ask(ReadRequest.setting(water))), 3, "only for the visit")
        toilet.isSeated = false
        XCTAssertEqual(try water.value(answer: ask(ReadRequest.session(.waterTemperature))), 3)
        XCTAssertFalse(try status(after: 61).userDetected)
    }

    func testADescaling() throws {
        func step(_ seconds: TimeInterval) throws -> DescalingStep { try status(after: seconds).descaling(on: .meraComfort) }
        try give(.startDescaling)
        XCTAssertEqual(try step(1), .preparing)
        XCTAssertEqual(try step(7), .waitingForUser)
        XCTAssertEqual(try step(600), .waitingForUser)
        try give(.confirmDescalingStep, after: 600)
        XCTAssertEqual(try status(after: 600).descalingMinutesLeft, 40)
        XCTAssertEqual(try status(after: 610).descalingMinutesLeft, 20)
        XCTAssertEqual(try step(621), .flushing)
        XCTAssertEqual(try step(627), .idle)
        let figures = try DescalingFigures(answer: ask(ReadRequest.descaling, after: 628))
        XCTAssertEqual(figures.numberOfDescalings, 5)
        XCTAssertEqual(figures.daysUntilDescaling, 120)
        try give(.startDescaling, after: 700)
        try give(.cancelDescaling, after: 701)
        XCTAssertEqual(try step(702), .flushing)
        XCTAssertEqual(try step(707), .idle)
        XCTAssertEqual(try DescalingFigures(answer: ask(ReadRequest.descaling, after: 708)).numberOfDescalings, 5)
    }

    func testTheArmsTheLidAndTheFilter() throws {
        try give(.startArmCleaning)
        XCTAssertEqual(try status().armCleaning, .both)
        try give(.nextArmCleaningStep)
        XCTAssertEqual(try status().armCleaning, .dryerArm)
        try give(.nextArmCleaningStep)
        XCTAssertEqual(try status().armCleaning, .done)
        XCTAssertEqual(try Counter.value(answer: ask(XCTUnwrap(ReadRequest.counter(17)))), 10)
        func lid() throws -> Int { try StoredPositions(answer: ask(ReadRequest.positions)).lid }
        try give(.raiseLid)
        XCTAssertEqual(try lid(), 9)
        try give(.startLidAdjustment)
        try give(.raiseLid)
        XCTAssertEqual(try lid(), 9, "not stored yet")
        try give(.saveLidAdjustment)
        XCTAssertEqual(try lid(), 10)
        try give(.calibrateLid)
        XCTAssertEqual(try lid(), 8)
        try give(.filterReplaced)
        XCTAssertEqual(try FilterFigures(answer: ask(ReadRequest.filter)).daysUntilChange, 365)
    }
}
