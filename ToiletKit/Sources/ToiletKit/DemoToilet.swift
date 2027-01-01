import Foundation

/// A Mera Comfort that does not exist, for trying the app without a toilet. It answers every
/// request in the toilet's own form, so that the app reads it as it reads a real one. It has no
/// connection, and the time a descaling takes is much shorter than on a real toilet.
public final class DemoToilet {
    private struct Run {
        /// The number of the command that started it: 0 anal shower, 1 lady shower, 2 dryer.
        let function: Int
        let since: Date
    }

    private static let runLengths: [TimeInterval] = [50, 30, 180]
    private static let preparing: TimeInterval = 6
    private static let descaling: TimeInterval = 20
    private static let flushing: TimeInterval = 5
    /// What the toilet says when the descaling begins, in minutes.
    private static let descalingMinutes = 40
    private static let day: TimeInterval = 86400

    /// Somebody sits down, or gets up: then everything stops, as on a real toilet.
    public var isSeated = false {
        didSet {
            guard isSeated != oldValue else { return }
            session = [:]
            if isSeated { count(18) } else { run = nil }
        }
    }

    private var settings: [StoredSetting: Int] = [:]
    private var session: [UInt8: Int] = [:]
    private var run: Run?
    private var registration = Registration.privateUse
    /// Both arms clean, or what is left of a cleaning that is under way.
    private var arms = 0
    private var positions: [AdjustablePart: Int] = [.lid: 9, .showerArm: 10, .dryerArm: 10]
    private var adjusted: (part: AdjustablePart, position: Int)?
    private var descalingNumber = 0
    private var descalingSince = Date.distantPast
    private var daysUntilDescaling = 118
    private var daysUntilFilter = 203
    private var filterChanges = 2
    private var lastFilter: Date
    private var descalings: [Date]
    private var counters: [Int: Int] = [
        0: 4_212_000, 1: 3_960_000, 3: 486, 4: 61, 5: 398, 6: 212, 7: 18, 8: 183, 10: 340, 11: 96, 12: 377, 13: 1204,
        14: 903, 15: 1388, 17: 9, 18: 1290, 19: 41, 20: 310, 21: 254, 22: 12, 23: 0, 24: 27, 25: 11
    ]
    private let faults: [UInt8]

    public init(now: Date = Date()) {
        func ago(_ days: Double) -> Date { now.addingTimeInterval(-days * Self.day) }
        lastFilter = ago(162)
        descalings = [62, 178, 301, 420].map(ago)
        let codes: [(Double, Int)] = [(3.2, 0x040B), (19.6, 0x050E), (41.1, 0x040B), (87.4, 0x0709), (102.3, 0x040B)]
        faults = codes.flatMap { Self.time(ago($0.0)) + Self.number($0.1, 2) }
        for item in ToiletModel.meraComfort.backupItems(mainRelease: 30) {
            settings[item] = (item.setting.maximum + 1) / 2
        }
        settings[StoredSetting(.common(.demoMode))] = 0
    }

    /// What the toilet would answer. Throws what it would refuse.
    public func answer(_ request: any ToiletRequest, at now: Date = Date()) throws -> [UInt8] {
        pass(now)
        let envelope = request.envelope
        let arguments = envelope.arguments.map(Int.init)
        let first = arguments.first ?? 0
        switch envelope.procedure {
        case 0x82:
            return Self.text("146.210.11.1", 12) + Self.text("HB0000EU000000", 20)
                + Self.text("01.12.2024", 10) + Self.text("AquaClean Mera Comfort", 40)
        case 0x86: return Self.text("15.01.2025", 10)
        case 0x0E: return [1, 1] + Self.text("30", 2) + Self.number(206, 2)
        case 0x0D: return list(arguments, status(now))
        case 0x59:
            let time = Int(now.timeIntervalSince1970)
            return list(arguments, [
                7: daysUntilFilter, 8: Int(lastFilter.timeIntervalSince1970), 10: filterChanges, 11: time, 19: time
            ])
        case 0x57:
            guard first == 19 else { throw ToiletError.refused(0x80) }
            return [19] + Self.time(now)
        case 0x45:
            let last = descalings.first ?? now
            let figures: [UInt8] = [0] + Self.number(daysUntilDescaling, 2) + Self.number(14, 2) + [1]
            return figures + Self.time(last) + Self.time(last.addingTimeInterval(-14 * Self.day))
                + Self.number(descalings.count, 2)
        case 0x49: return Self.number(counters[first] ?? 0, 4)
        case 0x4B: return durations(first)
        case 0x4D: return first == 0 ? faults + [1] : [1]
        case 0x4C:
            let shift = first == 0 ? 0 : -14 * Self.day
            return descalings.flatMap { Self.time($0.addingTimeInterval(shift)) } + [1, 0]
        case 0x55: return [registration.rawValue]
        case 0x56:
            registration = Registration(rawValue: UInt8(first)) ?? registration
            return []
        case 0x09:
            if let command = Command(rawValue: UInt8(first)) { carryOut(command, now) }
            return []
        default:
            return try setting(envelope.procedure, arguments)
        }
    }

    /// The stored settings, and those of the visit in progress.
    private func setting(_ procedure: UInt8, _ arguments: [Int]) throws -> [UInt8] {
        let isOfProfile = procedure == 0x53 || procedure == 0x54
        let isOfVisit = procedure == 0x07 || procedure == 0x08
        guard arguments.count > (isOfProfile ? 1 : 0) else { throw ToiletError.refused(0x80) }
        let number = UInt8(arguments[isOfProfile ? 1 : 0])
        let item: StoredSetting
        if isOfProfile || isOfVisit {
            guard let setting = ProfileSetting(rawValue: number),
                  let profile = UserProfile(rawValue: isOfProfile ? UInt8(arguments[0]) : 0)
            else { throw ToiletError.refused(0x80) }
            item = StoredSetting(.profile(setting), profile)
        } else {
            guard [0x51, 0x52, 0x0B].contains(procedure), let setting = CommonSetting(rawValue: number)
            else { throw ToiletError.refused(0x80) }
            item = StoredSetting(.common(setting))
        }
        guard let stored = settings[item] else { throw ToiletError.refused(0x80) }
        let isRead = [0x51, 0x53, 0x07].contains(procedure)
        if isRead { return Self.number(isOfVisit ? session[number] ?? stored : stored, 2) }
        guard arguments.count >= 3 else { throw ToiletError.refused(0x80) }
        let value = arguments[arguments.count - 2] | (arguments[arguments.count - 1] << 8)
        if isOfVisit { session[number] = value } else { settings[item] = value }
        return []
    }

    /// Whatever has ended or gone on by itself.
    private func pass(_ now: Date) {
        if let run, now.timeIntervalSince(run.since) >= Self.runLengths[run.function] { self.run = nil }
        let passed = now.timeIntervalSince(descalingSince)
        switch descalingNumber {
        case 1 where passed >= Self.preparing: descale(2, now)
        case 3 where passed >= Self.descaling:
            descale(4, now)
            descalings.insert(now, at: 0)
            daysUntilDescaling = 120
        case 4 where passed >= Self.flushing: descale(0, now)
        default: break
        }
    }

    private func descale(_ number: Int, _ now: Date) {
        descalingNumber = number
        descalingSince = now
    }

    private func carryOut(_ command: Command, _ now: Date) {
        if let (part, step) = command.adjustment {
            adjust(part, step)
            return
        }
        switch command {
        case .toggleAnalShower, .toggleLadyShower, .toggleDryer:
            let function = Int(command.rawValue)
            if run?.function == function {
                run = nil
            } else if isOccupied {
                run = Run(function: function, since: now)
                count([3, 6, 12][function])
            }
        case .stop: run = nil
        case .startArmCleaning: arms = 3
        case .nextArmCleaningStep:
            if arms == 2 { count(17) }
            arms = arms == 3 ? 2 : 0
        case .startDescaling: if descalingNumber == 0 { descale(1, now) }
        case .confirmDescalingStep: if descalingNumber == 2 { descale(3, now) }
        case .cancelDescaling: if descalingNumber != 0 { descale(4, now) }
        // A real toilet can find another position as well, without telling.
        case .calibrateLid: positions[.lid] = 8
        case .filterReplaced:
            daysUntilFilter = 365
            filterChanges += 1
            lastFilter = now
        default: break
        }
    }

    private func adjust(_ part: AdjustablePart, _ step: AdjustablePart.Step) {
        switch step {
        case .start: adjusted = (part, positions[part] ?? 0)
        case .increase, .decrease:
            guard let now = adjusted, now.part == part else { return }
            let position = now.position + (step == .increase ? 1 : -1)
            adjusted = (part, min(AdjustablePart.maximum, max(0, position)))
        case .save:
            if let now = adjusted, now.part == part { positions[part] = now.position }
            adjusted = nil
        }
    }

    private func count(_ counter: Int) { counters[counter, default: 0] += 1 }

    /// In demonstration mode a toilet says that somebody is there.
    private var isOccupied: Bool { isSeated || settings[StoredSetting(.common(.demoMode))] == 1 }

    private func status(_ now: Date) -> [Int: Int] {
        var minutes = 0
        if descalingNumber == 3 {
            let left = 1 - now.timeIntervalSince(descalingSince) / Self.descaling
            minutes = max(1, Int((Double(Self.descalingMinutes) * left).rounded(.up)))
        }
        return [
            0: isOccupied ? 1 : 0, 1: run?.function == 0 ? 1 : 0, 2: run?.function == 1 ? 1 : 0,
            3: run?.function == 2 ? 1 : 0, 4: descalingNumber, 5: minutes, 6: 0, 7: arms,
            11: 1, 12: positions[.lid] ?? 0, 13: positions[.showerArm] ?? 0, 14: positions[.dryerArm] ?? 0
        ]
    }

    private func durations(_ use: Int) -> [UInt8] {
        let some = [0: [48, 35, 41], 1: [32, 24], 4: [412, 238, 305]][use] ?? [0]
        return (0..<25).flatMap { Self.number(some[$0 % some.count], 2) }
    }

    /// The asked numbers, with how many there are in front.
    private func list(_ arguments: [Int], _ values: [Int: Int]) -> [UInt8] {
        let asked = arguments.dropFirst().prefix(arguments.first ?? 0)
        return [UInt8(asked.count)] + asked.flatMap { [UInt8($0)] + Self.number(values[$0] ?? 0, 4) }
    }

    private static func number(_ value: Int, _ bytes: Int) -> [UInt8] {
        (0..<bytes).map { UInt8((value >> ($0 * 8)) & 0xFF) }
    }

    private static func time(_ date: Date) -> [UInt8] { number(Int(date.timeIntervalSince1970), 4) }

    private static func text(_ text: String, _ length: Int) -> [UInt8] {
        let bytes = Array(text.utf8.prefix(length))
        return bytes + [UInt8](repeating: 0, count: length - bytes.count)
    }
}
