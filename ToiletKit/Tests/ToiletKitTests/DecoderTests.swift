import XCTest
@testable import ToiletKit

final class DecoderTests: XCTestCase {
    private var expected: Expected!

    override func setUpWithError() throws { expected = try Expected.load() }

    private func at(_ offset: Int) -> Date { Date(timeIntervalSince1970: TimeInterval(expected.time + offset)) }

    func testStatus() throws {
        let status = try ToiletStatus(answer: expected.answer("status"))
        XCTAssertTrue(status.userDetected)
        XCTAssertFalse(status.analShower)
        XCTAssertTrue(status.ladyShower)
        XCTAssertFalse(status.dryer)
        XCTAssertEqual(status.descaling(on: .meraComfort), .flushing)
        XCTAssertTrue(status.isBusy)
        XCTAssertEqual(status.descalingMinutesLeft, 14)
        XCTAssertEqual(status.errorCode, 0x040B)
        XCTAssertEqual(status.armCleaning, .both)
    }

    func testStatusWithoutArmCleaning() throws {
        let answer = try Array(expected.answer("status").dropLast(5))
        XCTAssertNil(try ToiletStatus(answer: answer).armCleaning)
        XCTAssertThrowsError(try ToiletStatus(answer: Array(answer.dropLast(5))))
    }

    func testPositions() throws {
        let positions = try StoredPositions(answer: expected.answer("positions"))
        XCTAssertFalse(positions.hasFlushModule)
        XCTAssertEqual([positions.lid, positions.showerArm, positions.dryerArm], [9, 8, 7])
    }

    func testDevice() throws {
        let device = try Identification(answer: expected.answer("identification"))
        XCTAssertEqual(device.articleNumber, "146.000.00.1")
        XCTAssertEqual(device.serialNumber, "HB0000EU000000")
        XCTAssertEqual(device.productionDate, "01.01.2020")
        XCTAssertEqual(device.model, "AquaClean Mera Comfort")
        let firmware = try FirmwareVersions(answer: expected.answer("firmware"))
        XCTAssertEqual(firmware.main, "RS30.0 TS201")
        XCTAssertEqual(firmware.modules[14], "RS30.0 TS214")
        XCTAssertEqual(firmware.modules.count, 12)
        XCTAssertEqual(firmware.mainRelease, 30)
    }

    func testMaintenance() throws {
        let descaling = try DescalingFigures(answer: expected.answer("descaling"))
        XCTAssertEqual(descaling.daysUntilDescaling, 121)
        XCTAssertEqual(descaling.daysOfGrace, 14)
        XCTAssertEqual(descaling.showersUntilConfirmation, 1)
        XCTAssertFalse(descaling.isShowerLocked)
        XCTAssertTrue(try DescalingFigures(answer: [UInt8](repeating: 0, count: 16)).isShowerLocked)
        XCTAssertEqual(descaling.lastDescaling, at(0))
        XCTAssertEqual(descaling.lastReminder, at(-86400))
        XCTAssertEqual(descaling.numberOfDescalings, 7)
        let filter = try FilterFigures(answer: expected.answer("filter"))
        XCTAssertEqual(filter.daysUntilChange, 102)
        XCTAssertEqual(filter.lastChange, at(0))
        XCTAssertEqual(filter.lastReminder, at(-500))
        XCTAssertEqual(filter.numberOfChanges, 2)
    }

    func testCounter() throws {
        XCTAssertEqual(try Counter.value(answer: expected.answer("counter18")), 70000)
    }

    func testDurations() throws {
        let durations = UseDurations(answer: try expected.answer("durations0"))
        XCTAssertEqual(durations.last, 300)
        XCTAssertEqual(durations.average, 121, "300, 41 and 21; the empty places do not count")
        XCTAssertNil(UseDurations(answer: [UInt8](repeating: 0, count: 50)).last, "no use yet")
        XCTAssertNil(UseDurations(answer: [44, 1]).average, "no such list")
    }

    func testErrorHistory() throws {
        let page = try History.errors(answer: expected.answer("errorHistory0"))
        XCTAssertEqual(page.events, [
            ErrorEvent(date: at(0), code: 0x040B),
            ErrorEvent(date: at(-900), code: 0x0501)
        ])
        XCTAssertTrue(page.isLast)
        XCTAssertFalse(try History.errors(answer: [0, 0, 0, 0, 0, 0, 0]).isLast)
        XCTAssertThrowsError(try History.errors(answer: [1, 2, 3]))
        XCTAssertThrowsError(try History.errors(answer: []))
    }

    func testFaultsAreCountedPerCode() {
        let events = [
            ErrorEvent(date: at(50), code: 0x0F0D), ErrorEvent(date: at(10), code: 0x040D),
            ErrorEvent(date: at(90), code: 0x040D), ErrorEvent(date: nil, code: 0x0136)
        ]
        let list = ErrorSummary.list(events)
        XCTAssertEqual(list.map(\.code), [0x040D, 0x0136, 0x0F0D])
        XCTAssertEqual(list.map(\.count), [2, 1, 1])
        XCTAssertEqual(list.map(\.last), [at(90), nil, at(50)])
        XCTAssertEqual(list.map(\.module), [4, 1, 15])
    }

    func testClock() throws {
        let event = ErrorEvent(date: at(1500), code: 1)
        XCTAssertEqual(event.corrected(secondsAhead: 1500, hasClock: true).date, at(0))
        XCTAssertNil(event.corrected(secondsAhead: 0, hasClock: false).date)
        let seconds = expected.time + 1500
        let answer = [19] + (0..<4).map { UInt8((seconds >> ($0 * 8)) & 0xFF) }
        XCTAssertEqual(try ToiletClock.secondsAhead(answer: answer, now: at(0)), 1500)
        XCTAssertNil(try ToiletClock.secondsAhead(answer: [19, 1, 0, 0, 0], now: at(0)))
        XCTAssertThrowsError(try ToiletClock.secondsAhead(answer: [11, 1, 0, 0, 0], now: at(0)))
        XCTAssertEqual(try ToiletClock.secondsAhead(listAnswer: [1] + answer + [0, 0, 0, 0, 0], now: at(0)), 1500)
        XCTAssertThrowsError(try ToiletClock.secondsAhead(listAnswer: [0] + answer, now: at(0)))
        XCTAssertThrowsError(try ToiletClock.secondsAhead(listAnswer: [], now: at(0)))
    }

    func testLogHasFaultsAndDescalingsByDay() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "UTC"))
        let noon = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 10, day: 23, hour: 12)))
        let day: TimeInterval = 86400
        let errors = [
            ErrorEvent(date: noon, code: 0x040D), ErrorEvent(date: nil, code: 0x0136),
            ErrorEvent(date: noon.addingTimeInterval(day), code: 0x0F0D)
        ]
        let descalings = [
            DescalingEvent(kind: .descaling, date: noon.addingTimeInterval(60)),
            DescalingEvent(kind: .reminder, date: noon.addingTimeInterval(120))
        ]
        let log = LogEntry.list(errors, descalings, secondsAhead: 600, hasClock: true)
        XCTAssertEqual(log.map(\.code), [0x0F0D, nil, 0x040D, 0x0136])
        XCTAssertEqual(log[1].date, noon.addingTimeInterval(-540))
        let days = LogDay.list(log, calendar: calendar)
        XCTAssertEqual(days.map(\.entries.count), [1, 2, 1])
        XCTAssertEqual(days[1].day, calendar.startOfDay(for: noon))
        XCTAssertNil(days[2].day)

        let undated = LogEntry.list(errors, descalings, secondsAhead: 0, hasClock: false)
        XCTAssertEqual(undated.map(\.date), [nil, nil, nil, nil])
        XCTAssertEqual(LogDay.list(undated, calendar: calendar).count, 1)
        XCTAssertTrue(LogDay.list([]).isEmpty)

        XCTAssertFalse(log.contains(where: \.isNew))
        let marked = LogEntry.list(errors, descalings, secondsAhead: 600, hasClock: true, seen: [errors[0], errors[1]])
        XCTAssertEqual(marked.map(\.isNew), [true, false, false, false])
    }

    func testDescalingHistory() throws {
        let page = try History.descalings(answer: expected.answer("descalingHistory1page2"), kind: .reminder)
        XCTAssertEqual(page.events, [
            DescalingEvent(kind: .reminder, date: at(0)),
            DescalingEvent(kind: .reminder, date: at(-1000))
        ])
        XCTAssertTrue(page.isLast)
        XCTAssertThrowsError(try History.descalings(answer: [1], kind: .descaling))
    }

    func testShortAnswersNeverCrash() {
        for length in 0..<16 {
            let answer = [UInt8](repeating: 9, count: length)
            _ = try? ToiletStatus(answer: answer)
            _ = try? StoredPositions(answer: answer)
            _ = try? Identification(answer: answer)
            _ = try? FirmwareVersions(answer: answer)
            _ = try? ToiletClock.secondsAhead(answer: answer, now: at(0))
            _ = try? ToiletClock.secondsAhead(listAnswer: answer, now: at(0))
            for setting in Setting.all { _ = try? setting.value(answer: answer) }
            _ = ToiletModel(advertisement: answer)
            _ = try? DescalingFigures(answer: answer)
            _ = try? FilterFigures(answer: answer)
            _ = try? Counter.value(answer: answer)
            _ = try? History.errors(answer: answer)
            _ = try? History.descalings(answer: answer, kind: .descaling)
        }
        XCTAssertThrowsError(try ToiletStatus(answer: []))
        XCTAssertThrowsError(try Counter.value(answer: [1, 2, 3]))
    }
}
