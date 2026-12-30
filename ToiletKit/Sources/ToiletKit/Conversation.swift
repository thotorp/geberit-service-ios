/// One question and its answer, frame by frame.
///
/// Pure logic: it owns no Bluetooth and no clock. The caller carries out the returned steps in
/// order, feeds every notification to `receive`, and calls `cancel` on a timeout or a lost link.
public struct Conversation {
    public enum Step: Equatable {
        case write(channel: Int, frame: [UInt8])
        case finished([UInt8])
        case failed(ToiletError)
    }

    private struct Incoming {
        let expected: Int
        var chunks: [Int: [UInt8]]
        var bitmap = [UInt8](repeating: 0, count: 8)

        mutating func insert(_ payload: [UInt8], at index: Int) {
            chunks[index] = payload
            bitmap[index / 8] |= UInt8(1 << (index % 8))
        }
    }

    private static let maximumFrames = 64

    private var request: Envelope?
    private var unsent: [(channel: Int, frame: [UInt8])] = []
    private var acknowledged: UInt32 = 0
    private var incoming: Incoming?

    public init() {}

    public var isBusy: Bool { request != nil }

    public mutating func start(_ request: any ToiletRequest) -> [Step] {
        guard self.request == nil else { return [.failed(.busy)] }
        let envelope = request.envelope
        self.request = envelope
        acknowledged = 0
        incoming = nil
        unsent = Wire.frames(for: envelope).enumerated().map { (channel: $0.offset, frame: $0.element) }
        let first = unsent.removeFirst()
        return [.write(channel: first.channel, frame: first.frame)]
    }

    public mutating func cancel() {
        request = nil
        unsent = []
        incoming = nil
    }

    public mutating func receive(_ frame: [UInt8]) -> [Step] {
        guard frame.count == Wire.frameLength else { return fail(.damagedAnswer) }
        switch frame[0] >> 5 {
        case 0: return receiveShort(frame)
        case 1: return receiveLongFirst(frame)
        case 2: return receiveLongNext(frame)
        case 3: return receiveControl(frame)
        default: return []
        }
    }

    // MARK: The request going out

    private mutating func receiveControl(_ frame: [UInt8]) -> [Step] {
        guard frame[1] == 0 else { return fail(.flowControl(frame[1])) }
        for index in 0..<4 { acknowledged |= UInt32(frame[4 + index]) << UInt32(index * 8) }
        // Frame n goes out when all the frames before it have been acknowledged.
        guard let next = unsent.first else { return [] }
        let needed = UInt32(1 << next.channel) - 1
        guard acknowledged & needed == needed else { return [] }
        unsent.removeFirst()
        return [.write(channel: next.channel, frame: next.frame)]
    }

    // MARK: The answer coming in

    private mutating func receiveShort(_ frame: [UInt8]) -> [Step] {
        let isFirst = frame[0] & 0x01 != 0
        let number = Int(frame[0] >> 1) & 0x03
        let payload = Array(frame[1...])
        if isFirst {
            if let incoming, incoming.expected == number + 1, incoming.chunks[0] == payload { return [] }
            var fresh = Incoming(expected: number + 1, chunks: [:])
            fresh.insert(payload, at: 0)
            incoming = fresh
        } else {
            guard var current = incoming, number < current.expected,
                  current.chunks[number] != payload else { return [] }
            current.insert(payload, at: number)
            incoming = current
        }
        guard let current = incoming, current.chunks.count == current.expected else { return [] }
        return [acknowledge(current)] + complete(current)
    }

    private mutating func receiveLongFirst(_ frame: [UInt8]) -> [Step] {
        let expected = Int(frame[1])
        let payload = Array(frame[2...])
        guard (1...Self.maximumFrames).contains(expected) else { return fail(.damagedAnswer) }
        if let incoming, incoming.expected == expected, incoming.chunks[0] == payload { return [] }
        var fresh = Incoming(expected: expected, chunks: [:])
        fresh.insert(payload, at: 0)
        incoming = fresh
        return continueLong(fresh)
    }

    private mutating func receiveLongNext(_ frame: [UInt8]) -> [Step] {
        let index = Int(frame[1])
        let payload = Array(frame[2...])
        guard var current = incoming, index < current.expected,
              current.chunks[index] != payload else { return [] }
        current.insert(payload, at: index)
        incoming = current
        return continueLong(current)
    }

    /// The toilet waits for an acknowledgement after every fourth frame and at the end.
    private mutating func continueLong(_ current: Incoming) -> [Step] {
        if current.chunks.count == current.expected { return [acknowledge(current)] + complete(current) }
        return current.chunks.count % 4 == 0 ? [acknowledge(current)] : []
    }

    private func acknowledge(_ current: Incoming) -> Step {
        .write(channel: 0, frame: Wire.acknowledgement(bitmap: current.bitmap))
    }

    private mutating func complete(_ current: Incoming) -> [Step] {
        incoming = nil
        let message = (0..<current.expected).flatMap { current.chunks[$0] ?? [] }
        let answer: Wire.Answer?
        do { answer = try Wire.answer(from: message) } catch { return fail(.damagedAnswer) }
        // A late answer to an earlier question must not be taken for the answer to this one.
        guard let answer, let request,
              answer.context == request.context, answer.procedure == request.procedure else { return [] }
        cancel()
        return [answer.status == 0 ? .finished(answer.result) : .failed(.refused(answer.status))]
    }

    private mutating func fail(_ error: ToiletError) -> [Step] {
        guard request != nil else { return [] }
        cancel()
        return [.failed(error)]
    }
}
