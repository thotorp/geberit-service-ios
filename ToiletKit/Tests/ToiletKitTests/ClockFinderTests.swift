import XCTest
@testable import ToiletKit

final class ClockFinderTests: XCTestCase {
    private static let minute: TimeInterval = 60
    private static let ahead: TimeInterval = 25 * minute
    private var now = Date(timeIntervalSince1970: 1_798_711_200)
    private var finder = ClockFinder()
    private var clock = FoundClock()

    override func setUp() {
        now = Date(timeIntervalSince1970: 1_798_711_200)
        finder = ClockFinder()
        clock = FoundClock()
        _ = finder.follow(shower: false, dryer: false, at: now)
        now += 60
    }

    private func shower(_ seconds: TimeInterval = 40, dryer: Bool = false) {
        XCTAssertFalse(finder.follow(shower: !dryer, dryer: dryer, at: now))
        now += seconds
        XCTAssertTrue(finder.follow(shower: false, dryer: false, at: now))
        XCTAssertFalse(finder.follow(shower: false, dryer: false, at: now))
    }

    /// What the toilet writes for a fault right now.
    private func fault(_ code: Int = 0x040D, ahead: TimeInterval = ClockFinderTests.ahead) -> ErrorEvent {
        ErrorEvent(date: now.addingTimeInterval(ahead), code: code)
    }

    private func read(_ fresh: ErrorEvent...) { clock = finder.learn(fresh, askedAt: now, known: clock) }

    private func assertAhead(_ minutes: Double, line: UInt = #line) {
        XCTAssertEqual(clock.secondsAhead ?? .nan, minutes * Self.minute, accuracy: 5, line: line)
    }

    func testFaultAtTheEndOfAShower() {
        read()
        now += 60
        shower()
        now += 4
        let new = fault()
        now += 30
        read(new)
        XCTAssertEqual(clock.secondsAhead ?? .nan, Self.ahead + 4, accuracy: 1)
        XCTAssertFalse(clock.hasFailed)
    }

    func testNothingIsGuessed() {
        let cases: [(String, () -> ErrorEvent)] = [
            ("not read before", { self.shower(); return self.fault() }),
            ("no shower", { self.read(); return self.fault() }),
            ("another part", { self.read(); self.shower(); return self.fault(0x0136) }),
            ("the dryer is not the shower", { self.read(); self.shower(dryer: true); return self.fault() }),
            ("two showers, one fault", {
                self.read(); self.shower(); self.now += 300; self.shower(); return self.fault()
            }),
            ("the next shower is still on", {
                self.read(); self.shower(); self.now += 20
                _ = self.finder.follow(shower: true, dryer: false, at: self.now)
                self.now += 70
                return self.fault()
            }),
            ("not followed to its end", {
                self.read()
                _ = self.finder.follow(shower: true, dryer: false, at: self.now)
                self.finder.lost()
                let new = self.fault()
                self.now += 720
                _ = self.finder.follow(shower: false, dryer: false, at: self.now)
                return new
            })
        ]
        for (name, play) in cases {
            setUp()
            let new = play()
            now += 40
            read(new)
            XCTAssertNil(clock.secondsAhead, name)
            XCTAssertTrue(clock.hasFailed, name)
        }
    }

    func testAShowerFromJustBeforeTheAppFollowedIsNotForgotten() {
        finder = ClockFinder()
        let new = fault()
        now += 2
        _ = finder.follow(shower: false, dryer: false, at: now)
        now += 4
        read()
        now += 900
        shower()
        now += 30
        read(new)
        XCTAssertNil(clock.secondsAhead)
    }

    func testAShowerThatEndsDuringTheReadingIsKept() {
        read()
        now += 60
        _ = finder.follow(shower: true, dryer: false, at: now)
        now += 20
        let askedAt = now
        now += 5
        _ = finder.follow(shower: false, dryer: false, at: now)
        let new = fault()
        clock = finder.learn([], askedAt: askedAt, known: clock)
        now += 240
        shower()
        now += 40
        read(new)
        XCTAssertNil(clock.secondsAhead)
    }

    func testWhatTwoFaultsAgreedOnIsNotGivenUpForOne() {
        func visit(_ ahead: TimeInterval) {
            now += 600
            read()
            now += 60
            shower()
            let new = fault(ahead: ahead)
            now += 40
            read(new)
        }
        visit(Self.ahead)
        XCTAssertFalse(clock.isSure)
        visit(Self.ahead + 8)
        XCTAssertTrue(clock.isSure)
        assertAhead(25)
        visit(-180)
        assertAhead(25)
        visit(-180)
        assertAhead(-3)
    }

    func testAToiletWithoutATime() {
        read()
        shower()
        now += 40
        read(ErrorEvent(date: Date(timeIntervalSince1970: 4000), code: 0x040D))
        XCTAssertEqual(clock, FoundClock())
    }

    func testIsKeptAsItIs() throws {
        read()
        shower()
        let new = fault()
        now += 40
        read(new)
        let kept = try JSONDecoder().decode(FoundClock.self, from: JSONEncoder().encode(clock))
        XCTAssertEqual(kept, clock)
    }
}
