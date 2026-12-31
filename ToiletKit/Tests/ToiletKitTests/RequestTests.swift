import XCTest
@testable import ToiletKit

final class RequestTests: XCTestCase {
    /// The whole list of what the app can ask, by context and procedure. All of them read.
    /// Writes such as 0x09 (commands), 0x4E (reset) and 0x52/0x54 (settings) must never get in here.
    private static let allowed: Set<[UInt8]> = [
        [1, 0x07], [1, 0x0D], [1, 0x0E], [1, 0x45], [1, 0x49], [1, 0x4B], [1, 0x4C], [1, 0x4D], [1, 0x59],
        [1, 0x51], [1, 0x53], [1, 0x55], [1, 0x57],
        [0, 0x82], [0, 0x86]
    ]

    private var everyRequest: [ReadRequest] {
        var all: [ReadRequest] = [
            .status, .positions, .identification, .commissioningDate, .firmware,
            .descaling, .filter, .clock, .clockInList, .appClock, .registration
        ]
        all += Setting.all.map { ReadRequest.setting($0) }
        all += ProfileSetting.allCases.map { ReadRequest.session($0) }
        all += (0..<ReadRequest.counterCount).compactMap { ReadRequest.counter($0) }
        all += UseDurations.Use.allCases.map { ReadRequest.durations($0) }
        for page in 0..<ReadRequest.maximumPages {
            all += [ReadRequest.errorHistory(page: page)].compactMap { $0 }
            all += DescalingEvent.Kind.allCases.compactMap { ReadRequest.descalingHistory($0, page: page) }
        }
        return all
    }

    func testOnlyReadsCanBeSent() {
        XCTAssertEqual(Set(everyRequest.map { [$0.context, $0.procedure] }), Self.allowed)
    }

    /// 0x45 reads in context 1, but clears faults in context 0.
    func testDescalingFiguresAreAskedInTheReadingContext() {
        XCTAssertEqual(ReadRequest.descaling.context, 1)
    }

    func testNeverMoreThanEightParameters() {
        for request in everyRequest where request.procedure == 0x0D || request.procedure == 0x59 {
            XCTAssertEqual(request.arguments.count, 13)
            XCTAssertLessThanOrEqual(request.arguments[0], 8, request.name)
        }
    }

    func testNumbersOutsideTheListGiveNoRequest() {
        XCTAssertNil(ReadRequest.counter(26))
        XCTAssertNil(ReadRequest.counter(-1))
        XCTAssertNil(ReadRequest.errorHistory(page: ReadRequest.maximumPages))
        XCTAssertNil(ReadRequest.descalingHistory(.descaling, page: -1))
    }

    func testOnlyTheSerialNumberIsPrivate() {
        XCTAssertEqual(everyRequest.filter(\.isPrivate), [.identification])
    }
}
