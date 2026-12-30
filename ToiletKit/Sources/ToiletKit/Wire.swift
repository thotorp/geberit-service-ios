/// Frames and checksums, as in the Homey app's `lib/aquaclean-protocol.js`.
enum Wire {
    static let frameLength = 20
    static let payloadLength = 19

    static func crc16(_ data: [UInt8]) -> UInt16 {
        var crc: UInt16 = 0x1234
        for byte in data {
            crc = ((crc << 8) | (crc >> 8)) ^ UInt16(byte)
            crc ^= (crc & 0xFF) >> 4
            crc ^= crc << 12
            crc ^= (crc & 0xFF) << 5
        }
        return crc
    }

    static func message(for request: Envelope) -> [UInt8] {
        let body: [UInt8] = [0x01, request.context, request.procedure, UInt8(request.arguments.count)]
            + request.arguments
        let crc = crc16(body)
        let header: [UInt8] = [
            0x04, 0xFF,
            UInt8(body.count >> 8), UInt8(body.count & 0xFF),
            UInt8(crc >> 8), UInt8(crc & 0xFF)
        ]
        return header + body
    }

    /// A request in one to four frames of 20 bytes; frame n goes to write channel n.
    static func frames(for request: Envelope) -> [[UInt8]] {
        let bytes = message(for: request)
        let count = (bytes.count + payloadLength - 1) / payloadLength
        precondition((1...4).contains(count), "A request fits in one to four frames.")
        return (0..<count).map { index in
            let start = index * payloadLength
            let part = Array(bytes[start..<min(bytes.count, start + payloadLength)])
            let head = index == 0 ? 0x11 | ((count - 1) << 1) : 0x10 | (index << 1)
            let padding = [UInt8](repeating: 0, count: payloadLength - part.count)
            return [UInt8(head)] + part + padding
        }
    }

    static func acknowledgement(bitmap: [UInt8]) -> [UInt8] {
        var frame = [UInt8](repeating: 0, count: frameLength)
        frame[0] = 0x70
        frame[2] = 8
        for (index, byte) in bitmap.prefix(8).enumerated() { frame[4 + index] = byte }
        return frame
    }

    struct Answer: Equatable {
        let status: UInt8
        let context: UInt8
        let procedure: UInt8
        let result: [UInt8]
    }

    /// nil for a message that is not an answer to a request.
    static func answer(from message: [UInt8]) throws -> Answer? {
        guard message.count >= 6 else { throw ToiletError.damagedAnswer }
        let length = Int(message[2]) << 8 | Int(message[3])
        guard message.count >= 6 + length else { throw ToiletError.damagedAnswer }
        let body = Array(message[6..<(6 + length)])
        let expected = UInt16(message[4]) << 8 | UInt16(message[5])
        guard crc16(body) == expected else { throw ToiletError.damagedAnswer }
        guard message[0] == 0x05 else { return nil }
        guard body.count >= 5, body.count >= 5 + Int(body[4]) else { throw ToiletError.damagedAnswer }
        return Answer(
            status: body[0],
            context: body[2],
            procedure: body[3],
            result: Array(body[5..<(5 + Int(body[4]))])
        )
    }
}

public enum ToiletError: Error, Equatable, Sendable {
    /// The toilet said no: status byte of the answer.
    case refused(UInt8)
    /// The toilet stopped the transfer of the request.
    case flowControl(UInt8)
    case damagedAnswer
    /// The answer was whole, but not of the shape this request gives.
    case unexpectedAnswer
    case timeout
    /// The connection was lost after the request had started: it may have been carried out.
    case interrupted
    case notConnected
    case busy
}
