import XCTest
@testable import ToiletKit

/// What the app can change on the toilet, all of it. A number that is not here cannot be sent.
final class WriteTests: XCTestCase {
    private static let allowed: Set<UInt8> = [0x08, 0x09, 0x0B, 0x52, 0x54, 0x56, 0x58]

    func testTheWholeListOfCommands() {
        XCTAssertEqual(Set(Command.allCases.map(\.rawValue)), [
            0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 33, 34, 35, 36, 47, 56, 57, 58, 59, 60, 61, 62, 63
        ])
        for command in Command.allCases {
            let envelope = WriteRequest.command(command).envelope
            XCTAssertEqual(envelope, Envelope(context: 1, procedure: 0x09, arguments: [command.rawValue]))
        }
    }

    /// 0x44 sets the clock, 0x45 in context 0 clears faults, 0x4E resets the statistics.
    func testOnlyTheReadingContextAndTheseProcedures() throws {
        for setting in Setting.all {
            for value in 0...setting.maximum {
                for request in try XCTUnwrap(WriteRequest.setting(setting, to: value)) {
                    XCTAssertEqual(request.envelope.context, 1)
                    XCTAssertTrue(Self.allowed.contains(request.envelope.procedure))
                }
            }
        }
    }

    func testBytesOfEverySortOfSetting() throws {
        let profile = try XCTUnwrap(WriteRequest.setting(.profile(.dryerTemperature), to: 5))
        XCTAssertEqual(profile.map(\.envelope), [Envelope(context: 1, procedure: 0x54, arguments: [0, 8, 5, 0])])
        let common = try XCTUnwrap(WriteRequest.setting(.common(.demoMode), to: 1))
        XCTAssertEqual(common.map(\.envelope), [
            Envelope(context: 1, procedure: 0x0B, arguments: [9, 1, 0]),
            Envelope(context: 1, procedure: 0x52, arguments: [9, 1, 0])
        ])
        let window = try XCTUnwrap(WriteRequest.setting(.lightWindow(.secondStart), to: 1260))
        XCTAssertEqual(window.map(\.envelope), [
            Envelope(context: 1, procedure: 0x58, arguments: [14, 0xEC, 0x04, 0, 0])
        ])
        let off = try XCTUnwrap(WriteRequest.setting(.lightWindow(.firstEnd), to: LightWindow.off))
        XCTAssertEqual(off.map(\.envelope), [
            Envelope(context: 1, procedure: 0x58, arguments: [13, 0xFF, 0xFF, 0, 0])
        ])
    }

    func testRegistration() throws {
        let bytes = Registration.allCases.map { WriteRequest.registration($0).envelope }
        XCTAssertEqual(bytes, [0, 1, 2].map { Envelope(context: 1, procedure: 0x56, arguments: [$0]) })
        XCTAssertEqual(try Registration(answer: [2]), .publicUse)
        XCTAssertThrowsError(try Registration(answer: [3]))
        XCTAssertThrowsError(try Registration(answer: []))
    }

    /// The visit in progress has no profile in the request.
    func testValuesForTheVisit() throws {
        let request = try XCTUnwrap(WriteRequest.session(.seatTemperature, to: 4))
        XCTAssertEqual(request.envelope, Envelope(context: 1, procedure: 0x08, arguments: [7, 4, 0]))
        XCTAssertEqual(ReadRequest.session(.seatTemperature).envelope, Envelope(context: 1, procedure: 0x07, arguments: [7]))
        for item in ProfileSetting.allCases {
            XCTAssertNotNil(WriteRequest.session(item, to: 0))
            XCTAssertNil(WriteRequest.session(item, to: Setting.profile(item).maximum + 1))
        }
    }

    func testWaterAndAirNeedSomebodyOnTheSeat() {
        let seated = Command.allCases.filter(\.needsSeatedUser)
        XCTAssertEqual(seated, [.toggleAnalShower, .toggleLadyShower, .toggleDryer])
        XCTAssertFalse(seated.contains(where: \.needsEmptySeat))
    }

    /// Geberit's numbers: start, save, one up, one down.
    func testCommandsOfTheAdjustableParts() {
        func numbers(_ part: AdjustablePart) -> [UInt8] {
            [.start, .save, .increase, .decrease].map { part.command($0).rawValue }
        }
        XCTAssertEqual(numbers(.lid), [33, 34, 35, 36])
        XCTAssertEqual(numbers(.showerArm), [56, 57, 58, 59])
        XCTAssertEqual(numbers(.dryerArm), [60, 61, 62, 63])
        for part in AdjustablePart.allCases {
            for step in AdjustablePart.Step.allCases {
                let found = part.command(step).adjustment
                XCTAssertEqual(found?.part, part)
                XCTAssertEqual(found?.step, step)
            }
        }
        XCTAssertNil(Command.stop.adjustment)
    }

    func testValuesOutsideTheRangeGiveNoRequest() {
        for setting in Setting.all {
            XCTAssertNil(WriteRequest.setting(setting, to: -1))
            XCTAssertNil(WriteRequest.setting(setting, to: setting.maximum + 1))
        }
        XCTAssertNil(WriteRequest.setting(.common(.lightColour), to: LightWindow.off))
    }

    /// 0x58 also sets the clock (11) and the maintenance figures (0 to 10): only the hours of the light may go out.
    func testGenericParametersAreTheLightHoursOnly() {
        XCTAssertEqual(LightWindow.allCases.map(\.rawValue), [12, 13, 14, 15])
    }

    func testWhatIsReadIsWithinTheRange() throws {
        XCTAssertEqual(try Setting.profile(.waterTemperature).value(answer: [5, 0]), 5)
        XCTAssertThrowsError(try Setting.profile(.waterTemperature).value(answer: [6, 0]))
        XCTAssertEqual(try Setting.common(.demoMode).value(answer: [1]), 1)
        XCTAssertEqual(try Setting.lightWindow(.firstStart).value(answer: [12, 0x68, 1, 0, 0]), 360)
        XCTAssertEqual(try Setting.lightWindow(.firstStart).value(answer: [12, 0xFF, 0xFF, 0, 0]), LightWindow.off)
        XCTAssertThrowsError(try Setting.lightWindow(.firstStart).value(answer: [13, 0, 0, 0, 0]))
        XCTAssertThrowsError(try Setting.common(.lightMode).value(answer: []))
    }

    func testWhatMovesNeedsAnEmptySeat() {
        let free = Command.allCases.filter { !$0.needsEmptySeat }
        let steps: Set<Command> = [
            .saveLidAdjustment, .raiseLid, .lowerLid, .saveShowerArmAdjustment, .increaseShowerArm, .decreaseShowerArm,
            .saveDryerArmAdjustment, .increaseDryerArm, .decreaseDryerArm
        ]
        XCTAssertEqual(Set(free), steps.union([
            .toggleAnalShower, .toggleLadyShower, .toggleDryer, .stop, .cancelDescaling, .unlockShower, .filterReplaced
        ]))
        let endings = Command.allCases.filter { !$0.needsNoDescaling }
        XCTAssertEqual(Set(endings), steps.union([
            .stop, .nextArmCleaningStep, .confirmDescalingStep, .cancelDescaling
        ]))
    }
}
