import Foundation

/// Safe little-endian reading. Every read outside the data gives nil, never a crash.
struct Bytes {
    let raw: [UInt8]

    init(_ raw: [UInt8]) { self.raw = raw }

    var count: Int { raw.count }

    func u8(_ offset: Int) -> Int? {
        guard offset >= 0, offset < raw.count else { return nil }
        return Int(raw[offset])
    }

    func u16(_ offset: Int) -> Int? {
        guard let low = u8(offset), let high = u8(offset + 1) else { return nil }
        return low | (high << 8)
    }

    func u32(_ offset: Int) -> Int? {
        guard let low = u16(offset), let high = u16(offset + 2) else { return nil }
        return low | (high << 16)
    }

    /// Fixed-width text, padded with zero bytes.
    func text(_ offset: Int, _ length: Int) -> String {
        guard offset >= 0, offset < raw.count else { return "" }
        let end = min(raw.count, offset + length)
        let part = raw[offset..<end].filter { $0 != 0 }
        return String(decoding: part, as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

public extension Array where Element == UInt8 {
    var hex: String { map { String(format: "%02x", Int($0)) }.joined() }

    init?(hex: String) {
        let digits = Array<Character>(hex)
        guard digits.count % 2 == 0 else { return nil }
        var out: [UInt8] = []
        out.reserveCapacity(digits.count / 2)
        var index = 0
        while index < digits.count {
            guard let byte = UInt8(String(digits[index...(index + 1)]), radix: 16) else { return nil }
            out.append(byte)
            index += 2
        }
        self = out
    }
}
