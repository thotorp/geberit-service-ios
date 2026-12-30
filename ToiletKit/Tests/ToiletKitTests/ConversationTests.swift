import XCTest
@testable import ToiletKit

final class ConversationTests: XCTestCase {
    private func frames(_ hex: [String]) throws -> [[UInt8]] {
        try hex.map { try XCTUnwrap([UInt8](hex: $0)) }
    }

    func testEveryRequestAndAnswerMatchesTheHomeyApp() throws {
        let expected = try Expected.load()
        XCTAssertGreaterThan(expected.cases.count, 15)
        for item in expected.cases {
            var exchange = Exchange()
            exchange.run(try request(named: item.name), answer: try frames(item.frames))
            XCTAssertEqual(exchange.written, item.written, "\(item.name) \(item.kind)")
            XCTAssertEqual(exchange.outcome, [.finished(try XCTUnwrap([UInt8](hex: item.result)))], item.name)
            XCTAssertFalse(exchange.conversation.isBusy)
        }
    }

    func testRefusalIsReported() throws {
        let expected = try Expected.load()
        var exchange = Exchange()
        exchange.run(try request(named: "errorHistory0"), answer: try frames(expected.refusal))
        XCTAssertEqual(exchange.outcome, [.failed(.refused(0x80))])
    }

    func testRepeatedFramesChangeNothing() throws {
        let expected = try Expected.load()
        let item = try XCTUnwrap(expected.cases.first { $0.name == "identification" })
        var exchange = Exchange()
        exchange.run(ReadRequest.identification, answer: try frames(item.frames.flatMap { [$0, $0] }))
        XCTAssertEqual(exchange.outcome, [.finished(try XCTUnwrap([UInt8](hex: item.result)))])
    }

    func testLateAnswerToAnotherQuestionIsIgnored() throws {
        let expected = try Expected.load()
        let late = try XCTUnwrap(expected.cases.first { $0.name == "descaling" })
        var exchange = Exchange()
        exchange.run(ReadRequest.status, answer: try frames(late.frames))
        XCTAssertEqual(exchange.outcome, [])
        XCTAssertTrue(exchange.conversation.isBusy)
    }

    func testDamagedAnswerIsNotUsed() throws {
        let expected = try Expected.load()
        let item = try XCTUnwrap(expected.cases.first { $0.name == "counter18" })
        var answer = try frames(item.frames)
        answer[0][12] ^= 0xFF
        var exchange = Exchange()
        exchange.run(try request(named: "counter18"), answer: answer)
        XCTAssertEqual(exchange.outcome, [.failed(.damagedAnswer)])
    }

    func testFlowControlErrorEndsTheRequest() {
        var conversation = Conversation()
        _ = conversation.start(ReadRequest.status)
        var frame = [UInt8](repeating: 0, count: 20)
        frame[0] = 0x70
        frame[1] = 0x03
        XCTAssertEqual(conversation.receive(frame), [.failed(.flowControl(3))])
        XCTAssertFalse(conversation.isBusy)
    }

    func testNothingIsSentTwiceAndStrayFramesAreHarmless() {
        var conversation = Conversation()
        XCTAssertEqual(conversation.receive([UInt8](repeating: 0, count: 20)), [])
        XCTAssertEqual(conversation.receive([1, 2, 3]), [])
        XCTAssertEqual(conversation.start(ReadRequest.descaling).count, 1)
        XCTAssertEqual(conversation.start(ReadRequest.status), [.failed(.busy)])
    }
}
