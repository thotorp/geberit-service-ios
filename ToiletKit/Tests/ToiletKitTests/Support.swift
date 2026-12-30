import Foundation
import XCTest
@testable import ToiletKit

struct Expected: Decodable {
    struct Written: Decodable, Equatable {
        let channel: Int
        let hex: String
    }

    struct Case: Decodable {
        let name: String
        let kind: String
        let frames: [String]
        let written: [Written]
        let result: String
    }

    let time: Int
    let refusal: [String]
    let cases: [Case]

    static func load() throws -> Expected {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "expected", withExtension: "json"))
        return try JSONDecoder().decode(Expected.self, from: Data(contentsOf: url))
    }

    func answer(_ name: String) throws -> [UInt8] {
        let found = try XCTUnwrap(cases.first { $0.name == name }, name)
        return try XCTUnwrap([UInt8](hex: found.result))
    }
}

func request(named name: String) throws -> any ToiletRequest {
    switch name {
    case "status": return ReadRequest.status
    case "positions": return ReadRequest.positions
    case "identification": return ReadRequest.identification
    case "commissioningDate": return ReadRequest.commissioningDate
    case "firmware": return ReadRequest.firmware
    case "descaling": return ReadRequest.descaling
    case "filter": return ReadRequest.filter
    case "counter18": return try XCTUnwrap(ReadRequest.counter(18))
    case "durations0": return ReadRequest.durations(.analShower)
    case "errorHistory0": return try XCTUnwrap(ReadRequest.errorHistory(page: 0))
    case "descalingHistory1page2": return try XCTUnwrap(ReadRequest.descalingHistory(.reminder, page: 2))
    case "readWaterTemperature": return ReadRequest.setting(.profile(.waterTemperature))
    case "readLightColour": return ReadRequest.setting(.common(.lightColour))
    case "storeWaterTemperature":
        return try XCTUnwrap(WriteRequest.setting(.profile(.waterTemperature), to: 5)?.first)
    case "applyLightColour": return try XCTUnwrap(WriteRequest.setting(.common(.lightColour), to: 6)?.first)
    case "storeLightColour": return try XCTUnwrap(WriteRequest.setting(.common(.lightColour), to: 6)?.last)
    case "startDescaling": return WriteRequest.command(.startDescaling)
    case "filterReplaced": return WriteRequest.command(.filterReplaced)
    default:
        XCTFail("Unknown request \(name)")
        return ReadRequest.status
    }
}

/// Plays the toilet: acknowledges every frame of the question, then sends the answer.
struct Exchange {
    var conversation = Conversation()
    var written: [Expected.Written] = []
    var outcome: [Conversation.Step] = []

    mutating func run(_ request: any ToiletRequest, answer: [[UInt8]]) {
        let total = Wire.frames(for: request.envelope).count
        take(conversation.start(request))
        for sent in 1...total {
            var bitmap = [UInt8](repeating: 0, count: 8)
            bitmap[0] = UInt8((1 << sent) - 1)
            take(conversation.receive(Wire.acknowledgement(bitmap: bitmap)))
        }
        for frame in answer { take(conversation.receive(frame)) }
    }

    mutating func take(_ steps: [Conversation.Step]) {
        for step in steps {
            if case .write(let channel, let frame) = step {
                written.append(Expected.Written(channel: channel, hex: frame.hex))
            } else {
                outcome.append(step)
            }
        }
    }
}
