import Foundation

public enum DescalingStep: Equatable, Sendable {
    case idle, preparing, waitingForUser, descaling, flushing
    /// The Tuma stops a second time.
    case waitingAgain
    case unknown(Int)

    /// The Tuma counts its steps in another order than the others.
    public init(_ value: Int, model: ToiletModel) {
        guard model.isTuma else {
            self.init(value)
            return
        }
        switch value {
        case 0: self = .idle
        case 1, 3: self = .descaling
        case 2: self = .waitingForUser
        case 4: self = .waitingAgain
        default: self = .unknown(value)
        }
    }

    public var needsUser: Bool { self == .waitingForUser || self == .waitingAgain }

    private init(_ value: Int) {
        switch value {
        case 0: self = .idle
        case 1: self = .preparing
        case 2: self = .waitingForUser
        case 3: self = .descaling
        case 4: self = .flushing
        default: self = .unknown(value)
        }
    }
}

public enum ArmCleaning: Equatable, Sendable {
    case done, showerArm, dryerArm, both
    case unknown(Int)

    init(_ value: Int) {
        switch value {
        case 0: self = .done
        case 1: self = .showerArm
        case 2: self = .dryerArm
        case 3: self = .both
        default: self = .unknown(value)
        }
    }
}

/// Values by position: the ids the toilet repeats in this answer are not reliable.
private func parameterValues(_ answer: [UInt8], count: Int) throws -> [Int] {
    let values = availableValues(answer, count: count)
    guard values.count == count else { throw ToiletError.unexpectedAnswer }
    return values
}

private func availableValues(_ answer: [UInt8], count: Int) -> [Int] {
    let bytes = Bytes(answer)
    return Array((0..<count).lazy.map { bytes.u32(1 + $0 * 5 + 1) }.prefix { $0 != nil }.compactMap { $0 })
}

public struct ToiletStatus: Equatable, Sendable {
    public let userDetected: Bool
    public let analShower: Bool
    public let ladyShower: Bool
    public let dryer: Bool
    /// 0 when nothing goes on; what the other numbers mean depends on the model.
    public let descalingNumber: Int
    public let descalingMinutesLeft: Int
    public let errorCode: Int
    /// nil on a toilet that does not keep it.
    public let armCleaning: ArmCleaning?

    public init(answer: [UInt8]) throws {
        let values = availableValues(answer, count: 8)
        guard values.count >= 7 else { throw ToiletError.unexpectedAnswer }
        userDetected = values[0] != 0
        analShower = values[1] != 0
        ladyShower = values[2] != 0
        dryer = values[3] != 0
        descalingNumber = values[4]
        descalingMinutesLeft = values[5]
        errorCode = values[6]
        armCleaning = values.count > 7 ? ArmCleaning(values[7]) : nil
    }

    public var isBusy: Bool { analShower || ladyShower || dryer }

    public func descaling(on model: ToiletModel) -> DescalingStep { DescalingStep(descalingNumber, model: model) }
}

public struct StoredPositions: Equatable, Sendable {
    public let hasFlushModule: Bool
    public let lid: Int
    public let showerArm: Int
    public let dryerArm: Int

    public init(answer: [UInt8]) throws {
        let values = try parameterValues(answer, count: 4)
        hasFlushModule = values[0] & 1 != 0
        lid = values[1]
        showerArm = values[2]
        dryerArm = values[3]
    }

    public subscript(part: AdjustablePart) -> Int {
        switch part {
        case .lid: return lid
        case .showerArm: return showerArm
        case .dryerArm: return dryerArm
        }
    }
}

public struct Identification: Equatable, Sendable {
    public let articleNumber: String
    public let serialNumber: String
    public let productionDate: String
    public let model: String

    public init(answer: [UInt8]) throws {
        let bytes = Bytes(answer)
        guard bytes.count >= 32 else { throw ToiletError.unexpectedAnswer }
        articleNumber = bytes.text(0, 12)
        serialNumber = bytes.text(12, 20)
        productionDate = bytes.text(32, 10)
        model = bytes.text(42, 40)
    }
}

public struct FirmwareVersions: Equatable, Sendable {
    /// Module number to version, for example 1: "RS30.0 TS206".
    public let modules: [Int: String]
    public var main: String? { modules[1] }

    public init(answer: [UInt8]) throws {
        let bytes = Bytes(answer)
        guard let count = bytes.u8(0) else { throw ToiletError.unexpectedAnswer }
        var found: [Int: String] = [:]
        for index in 0..<count {
            let offset = 1 + index * 5
            guard let id = bytes.u8(offset), let build = bytes.u16(offset + 3) else { break }
            found[id] = "RS\(bytes.text(offset + 1, 2)).0 TS\(build)"
        }
        modules = found
    }

    /// 30 of "RS30.0 TS206".
    public var mainRelease: Int? {
        main.flatMap { Int($0.dropFirst(2).prefix { $0.isNumber }) }
    }
}

public enum ToiletClock {
    /// How many seconds the toilet's clock is ahead of the phone's. nil if the answer is no time.
    public static func secondsAhead(answer: [UInt8], now: Date) throws -> TimeInterval? {
        let bytes = Bytes(answer)
        // The number of the parameter first, then its value.
        guard bytes.u8(0) == 19, let seconds = bytes.u32(1) else { throw ToiletError.unexpectedAnswer }
        let ahead = TimeInterval(seconds) - now.timeIntervalSince1970
        return abs(ahead) < 30 * 86400 ? ahead : nil
    }

    /// The same from the answer to a list: the number of parameters comes before the first one.
    public static func secondsAhead(listAnswer: [UInt8], now: Date) throws -> TimeInterval? {
        guard listAnswer.first == 1 else { throw ToiletError.unexpectedAnswer }
        return try secondsAhead(answer: Array(listAnswer.dropFirst()), now: now)
    }
}

private func date(_ seconds: Int?) -> Date? {
    guard let seconds, seconds > 0 else { return nil }
    return Date(timeIntervalSince1970: TimeInterval(seconds))
}

public struct DescalingFigures: Equatable, Sendable {
    public let daysUntilDescaling: Int
    /// Days of grace after the descaling is due, before the shower is locked.
    public let daysOfGrace: Int
    public let showersUntilConfirmation: Int
    public let lastDescaling: Date?
    public let lastReminder: Date?
    public let numberOfDescalings: Int
    /// The descaling is overdue, and the shower does not start until it is unlocked.
    public var isShowerLocked: Bool { showersUntilConfirmation == 0 }

    public init(answer: [UInt8]) throws {
        let bytes = Bytes(answer)
        guard let days = bytes.u16(1), let grace = bytes.u16(3), let showers = bytes.u8(5),
              let last = bytes.u32(6), let reminder = bytes.u32(10), let number = bytes.u16(14)
        else { throw ToiletError.unexpectedAnswer }
        daysUntilDescaling = days
        daysOfGrace = grace
        showersUntilConfirmation = showers
        lastDescaling = date(last)
        lastReminder = date(reminder)
        numberOfDescalings = number
    }
}

public struct FilterFigures: Equatable, Sendable {
    public let daysUntilChange: Int?
    public let lastChange: Date?
    /// Record 9 is the last reminder, not the next change.
    public let lastReminder: Date?
    public let numberOfChanges: Int?

    public init(answer: [UInt8]) throws {
        let bytes = Bytes(answer)
        guard let count = bytes.u8(0) else { throw ToiletError.unexpectedAnswer }
        var records: [Int: Int] = [:]
        for index in 0..<count {
            let offset = 1 + index * 5
            guard let id = bytes.u8(offset), let value = bytes.u32(offset + 1) else { break }
            records[id] = value
        }
        daysUntilChange = records[7]
        lastChange = date(records[8])
        lastReminder = date(records[9])
        numberOfChanges = records[10]
    }
}

public enum Counter {
    public static func value(answer: [UInt8]) throws -> Int {
        guard let value = Bytes(answer).u32(0) else { throw ToiletError.unexpectedAnswer }
        return value
    }
}

/// How long the latest uses of one function lasted, in seconds.
public struct UseDurations: Equatable, Sendable {
    /// The toilet's own numbers for its lists.
    public enum Use: UInt8, CaseIterable, Sendable {
        case analShower = 0
        case ladyShower = 1
        case visit = 4
    }

    static let perPage = 25
    /// nil when there has been no use yet.
    public let last: Int?
    public let average: Int?

    /// 25 numbers of two bytes, the newest first and 0 where there is none. A shorter answer
    /// is how the toilet says that it has no such list.
    public init(answer: [UInt8]) {
        let bytes = Bytes(answer)
        let all = (0..<Self.perPage).compactMap { bytes.u16($0 * 2) }
        let uses = all.count == Self.perPage ? all.filter { $0 > 0 } : []
        last = uses.first
        average = uses.isEmpty ? nil : Int((Double(uses.reduce(0, +)) / Double(uses.count)).rounded())
    }
}

public struct ErrorEvent: Equatable, Hashable, Codable, Sendable {
    public let date: Date?
    public let code: Int

    /// With the toilet's own clock corrected, or without a time when the toilet keeps none.
    public func corrected(secondsAhead: TimeInterval, hasClock: Bool) -> ErrorEvent {
        ErrorEvent(date: hasClock ? date?.addingTimeInterval(-secondsAhead) : nil, code: code)
    }
}

/// One fault code, however many times it has happened.
public struct ErrorSummary: Equatable, Identifiable, Sendable {
    public let code: Int
    public let count: Int
    public let last: Date?
    public var id: Int { code }
    /// The part of the toilet the code belongs to.
    public var module: Int { code >> 8 }

    /// Most frequent first.
    public static func list(_ events: [ErrorEvent]) -> [ErrorSummary] {
        Dictionary(grouping: events, by: \.code)
            .map { ErrorSummary(code: $0.key, count: $0.value.count, last: $0.value.compactMap(\.date).max()) }
            .sorted { ($1.count, $0.code) < ($0.count, $1.code) }
    }
}

public struct DescalingEvent: Equatable, Hashable, Sendable {
    public enum Kind: UInt8, CaseIterable, Sendable {
        case descaling = 0
        case reminder = 1
    }
    public let kind: Kind
    public let date: Date
}

/// One line of the log: a fault, or a descaling when there is no code.
public struct LogEntry: Equatable, Hashable, Sendable {
    public let date: Date?
    public let code: Int?
    /// A fault the owner has not seen before.
    public var isNew = false

    /// Faults and finished descalings together, with the toilet's own clock corrected. Newest
    /// first, and those without a time last. The reminders to descale are not in it.
    /// seen: the faults the owner has seen, as the toilet gave them. nil when that is not known.
    public static func list(
        _ errors: [ErrorEvent], _ descalings: [DescalingEvent], secondsAhead: TimeInterval, hasClock: Bool,
        seen: Set<ErrorEvent>? = nil
    ) -> [LogEntry] {
        let faults = errors.map { LogEntry(date: $0.date, code: $0.code, isNew: seen?.contains($0) == false) }
        let others = descalings.filter { $0.kind == .descaling }.map { LogEntry(date: $0.date, code: nil) }
        return (faults + others)
            .map { entry in
                let date = hasClock ? entry.date?.addingTimeInterval(-secondsAhead) : nil
                return LogEntry(date: date, code: entry.code, isNew: entry.isNew)
            }
            .enumerated()
            // Equal times keep the order of the toilet.
            .sorted { ($1.element.date ?? .distantPast, $0.offset) < ($0.element.date ?? .distantPast, $1.offset) }
            .map(\.element)
    }
}

/// The lines of one day. The day is nil for those without a time.
public struct LogDay: Equatable, Sendable {
    public let day: Date?
    public let entries: [LogEntry]

    /// Keeps the order of the lines.
    public static func list(_ entries: [LogEntry], calendar: Calendar = .current) -> [LogDay] {
        var days: [(day: Date?, entries: [LogEntry])] = []
        for entry in entries {
            let day = entry.date.map(calendar.startOfDay)
            if days.isEmpty || days[days.count - 1].day != day { days.append((day, [])) }
            days[days.count - 1].entries.append(entry)
        }
        return days.map { LogDay(day: $0.day, entries: $0.entries) }
    }
}

public struct HistoryPage<Event> {
    public let events: [Event]
    public let isLast: Bool
}

extension HistoryPage: Equatable where Event: Equatable {}
extension HistoryPage: Sendable where Event: Sendable {}

public enum History {
    /// Six bytes per fault (time, code), then one byte that is not 0 on the last page.
    public static func errors(answer: [UInt8]) throws -> HistoryPage<ErrorEvent> {
        guard let last = answer.last, (answer.count - 1) % 6 == 0 else { throw ToiletError.unexpectedAnswer }
        let bytes = Bytes(answer)
        var events: [ErrorEvent] = []
        for offset in stride(from: 0, to: answer.count - 1, by: 6) {
            guard let time = bytes.u32(offset), let code = bytes.u16(offset + 4) else { break }
            if time != 0 || code != 0 { events.append(ErrorEvent(date: date(time), code: code)) }
        }
        return HistoryPage(events: events, isLast: last > 0)
    }

    /// Four bytes per time, then two bytes, of which the first is not 0 on the last page.
    public static func descalings(answer: [UInt8], kind: DescalingEvent.Kind) throws -> HistoryPage<DescalingEvent> {
        guard answer.count >= 2, (answer.count - 2) % 4 == 0 else { throw ToiletError.unexpectedAnswer }
        let bytes = Bytes(answer)
        let events = stride(from: 0, to: answer.count - 2, by: 4)
            .compactMap { date(bytes.u32($0)) }
            .map { DescalingEvent(kind: kind, date: $0) }
        return HistoryPage(events: events, isLast: answer[answer.count - 2] > 0)
    }
}
