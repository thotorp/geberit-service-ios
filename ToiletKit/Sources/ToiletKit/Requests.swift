/// What goes to the toilet. Only this package can make one, so a request that is not on the
/// lists below cannot be sent by mistake. `RequestTests` and `WriteTests` hold both lists.
public struct Envelope: Equatable, Sendable {
    let context: UInt8
    let procedure: UInt8
    let arguments: [UInt8]
}

public protocol ToiletRequest: Sendable {
    var name: String { get }
    var envelope: Envelope { get }
    /// The answer holds the serial number: keep it out of shared logs.
    var isPrivate: Bool { get }
}

/// Everything this app can ask the toilet for. These change nothing.
public struct ReadRequest: ToiletRequest, Equatable {
    public let name: String
    public let envelope: Envelope

    var context: UInt8 { envelope.context }
    var procedure: UInt8 { envelope.procedure }
    var arguments: [UInt8] { envelope.arguments }

    private init(_ name: String, context: UInt8 = 0x01, _ procedure: UInt8, _ arguments: [UInt8] = []) {
        self.name = name
        envelope = Envelope(context: context, procedure: procedure, arguments: arguments)
    }

    /// Parameters 0 to 7. Never more than eight in one request: a longer list has been
    /// reported to stop the filter reading until the toilet's mains is switched off.
    public static let status = ReadRequest("Status", 0x0D, parameterList([0, 1, 2, 3, 4, 5, 6, 7]))
    /// Connected modules and the stored positions of the lid and the two arms.
    public static let positions = ReadRequest("Positions", 0x0D, parameterList([11, 12, 13, 14]))
    public static let identification = ReadRequest("Identification", context: 0x00, 0x82)
    public static let commissioningDate = ReadRequest("Commissioning date", context: 0x00, 0x86)
    public static let firmware = ReadRequest(
        "Firmware", 0x0E, [12, 1, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 14]
    )
    public static let descaling = ReadRequest("Descaling", 0x45)
    public static let filter = ReadRequest("Filter", 0x59, [8, 0, 1, 2, 3, 7, 8, 9, 10, 0, 0, 0, 0])
    /// The toilet's own clock, generic parameter 19. Not known to answer on every model.
    public static let clock = ReadRequest("Clock", 0x57, [19])
    /// The same clock asked for as a list, for a toilet that does not answer the first request.
    public static let clockInList = ReadRequest("Clock in list", 0x59, parameterList([19]))
    /// The clock an app sets, generic parameter 11. Only for the log.
    public static let appClock = ReadRequest("App clock", 0x59, parameterList([11]))
    public static let registration = ReadRequest("Registration", 0x55)

    public static let counterCount = 26
    /// nil outside 0 to 25.
    public static func counter(_ index: Int) -> ReadRequest? {
        guard (0..<counterCount).contains(index) else { return nil }
        return ReadRequest("Counter \(index)", 0x49, [UInt8(index)])
    }

    /// How long the 25 latest uses lasted, newest first.
    public static func durations(_ use: UseDurations.Use) -> ReadRequest {
        ReadRequest("Durations \(use.rawValue)", 0x4B, [use.rawValue, 0])
    }

    /// The most pages this app reads of one history, whatever the toilet answers.
    public static let maximumPages = 20

    public static func errorHistory(page: Int) -> ReadRequest? {
        guard (0..<maximumPages).contains(page) else { return nil }
        return ReadRequest("Fault history page \(page)", 0x4D, [UInt8(page)])
    }

    public static func descalingHistory(_ kind: DescalingEvent.Kind, page: Int) -> ReadRequest? {
        guard (0..<maximumPages).contains(page) else { return nil }
        return ReadRequest("Descaling history \(kind.rawValue) page \(page)", 0x4C, [kind.rawValue, UInt8(page)])
    }

    /// The stored value of a setting. The profile counts for the settings of a person only.
    public static func setting(_ setting: Setting, of profile: UserProfile = .basic) -> ReadRequest {
        switch setting {
        case .profile(let item):
            return ReadRequest("Read \(setting.logName) \(profile.rawValue)", 0x53, [profile.rawValue, item.rawValue])
        case .common(let item):
            return ReadRequest("Read \(setting.logName)", 0x51, [item.rawValue])
        case .lightWindow(let item):
            return ReadRequest("Read \(setting.logName)", 0x57, [item.rawValue])
        }
    }

    /// The value in use for the visit in progress, whatever is stored.
    public static func session(_ item: ProfileSetting) -> ReadRequest {
        ReadRequest("Read \(item) for the visit", 0x07, [item.rawValue])
    }

    public var isPrivate: Bool { procedure == 0x82 }

    static func parameterList(_ ids: [UInt8]) -> [UInt8] {
        precondition(ids.count <= 8, "Never more than eight system parameters in one request.")
        var out = [UInt8](repeating: 0, count: 13)
        out[0] = UInt8(ids.count)
        for (index, id) in ids.enumerated() { out[index + 1] = id }
        return out
    }
}

/// The commands this app can give, with the toilet's own numbers. Numbers that reset or
/// overwrite something on the toilet (21 to 25, 48) are left out on purpose.
public enum Command: UInt8, CaseIterable, Sendable {
    /// The first three start what is off and stop what is on, as on the remote control.
    case toggleAnalShower = 0
    case toggleLadyShower = 1
    case toggleDryer = 2
    /// Ends the showers and the dryer.
    case stop = 3
    case startArmCleaning = 4
    case nextArmCleaningStep = 5
    case startDescaling = 6
    case confirmDescalingStep = 7
    case cancelDescaling = 8
    /// Lets the owner shower a little more when the descaling is overdue.
    case unlockShower = 9
    case toggleLid = 10
    case calibrateLid = 11
    case startLidAdjustment = 33
    case saveLidAdjustment = 34
    case raiseLid = 35
    case lowerLid = 36
    case filterReplaced = 47
    case startShowerArmAdjustment = 56
    case saveShowerArmAdjustment = 57
    case increaseShowerArm = 58
    case decreaseShowerArm = 59
    case startDryerArmAdjustment = 60
    case saveDryerArmAdjustment = 61
    case increaseDryerArm = 62
    case decreaseDryerArm = 63

    /// Water and warm air: only with somebody on the seat.
    public var needsSeatedUser: Bool { [.toggleAnalShower, .toggleLadyShower, .toggleDryer].contains(self) }

    /// The part a command adjusts, and what it does to it. nil for all other commands.
    public var adjustment: (part: AdjustablePart, step: AdjustablePart.Step)? {
        for part in AdjustablePart.allCases {
            for step in AdjustablePart.Step.allCases where part.command(step) == self { return (part, step) }
        }
        return nil
    }

    /// These move an arm or the lid, or let water run.
    public var needsEmptySeat: Bool {
        switch self {
        case .startArmCleaning, .nextArmCleaningStep, .startDescaling, .confirmDescalingStep,
             .toggleLid, .calibrateLid, .startLidAdjustment, .startShowerArmAdjustment, .startDryerArmAdjustment:
            return true
        case .toggleAnalShower, .toggleLadyShower, .toggleDryer, .stop,
             .cancelDescaling, .unlockShower, .saveLidAdjustment, .raiseLid, .lowerLid, .filterReplaced,
             .saveShowerArmAdjustment, .increaseShowerArm, .decreaseShowerArm,
             .saveDryerArmAdjustment, .increaseDryerArm, .decreaseDryerArm:
            return false
        }
    }

    /// Not to be started while the toilet descales. Steps that end something already begun may go on.
    public var needsNoDescaling: Bool {
        switch self {
        case .toggleAnalShower, .toggleLadyShower, .toggleDryer, .toggleLid,
             .startArmCleaning, .startDescaling, .unlockShower, .calibrateLid, .startLidAdjustment, .filterReplaced,
             .startShowerArmAdjustment, .startDryerArmAdjustment:
            return true
        case .stop, .nextArmCleaningStep, .confirmDescalingStep, .cancelDescaling, .saveLidAdjustment,
             .raiseLid, .lowerLid, .saveShowerArmAdjustment, .increaseShowerArm, .decreaseShowerArm,
             .saveDryerArmAdjustment, .increaseDryerArm, .decreaseDryerArm:
            return false
        }
    }
}

/// A part with a basic position that can be set: start, one step at a time, and save.
public enum AdjustablePart: String, CaseIterable, Codable, Sendable {
    case lid, showerArm, dryerArm

    public enum Step: CaseIterable, Sendable {
        case start, save, increase, decrease
    }

    /// The highest position; the lowest is 0.
    public static let maximum = 19

    public func command(_ step: Step) -> Command {
        switch (self, step) {
        case (.lid, .start): return .startLidAdjustment
        case (.lid, .save): return .saveLidAdjustment
        case (.lid, .increase): return .raiseLid
        case (.lid, .decrease): return .lowerLid
        case (.showerArm, .start): return .startShowerArmAdjustment
        case (.showerArm, .save): return .saveShowerArmAdjustment
        case (.showerArm, .increase): return .increaseShowerArm
        case (.showerArm, .decrease): return .decreaseShowerArm
        case (.dryerArm, .start): return .startDryerArmAdjustment
        case (.dryerArm, .save): return .saveDryerArmAdjustment
        case (.dryerArm, .increase): return .increaseDryerArm
        case (.dryerArm, .decrease): return .decreaseDryerArm
        }
    }
}

/// Everything this app can change on the toilet.
public struct WriteRequest: ToiletRequest, Equatable {
    public let name: String
    public let envelope: Envelope

    public var isPrivate: Bool { false }

    private init(_ name: String, _ procedure: UInt8, _ arguments: [UInt8]) {
        self.name = name
        envelope = Envelope(context: 0x01, procedure: procedure, arguments: arguments)
    }

    public static func command(_ command: Command) -> WriteRequest {
        WriteRequest("Command \(command)", 0x09, [command.rawValue])
    }

    public static func registration(_ value: Registration) -> WriteRequest {
        WriteRequest("Store registration = \(value.rawValue)", 0x56, [value.rawValue])
    }

    /// Applies until the user leaves the seat. The stored settings stay as they are.
    public static func session(_ item: ProfileSetting, to value: Int) -> WriteRequest? {
        guard Setting.profile(item).accepts(value) else { return nil }
        return WriteRequest(
            "Set \(item) = \(value) for the visit", 0x08, [item.rawValue, UInt8(value & 0xFF), UInt8(value >> 8)]
        )
    }

    /// The requests that store a value, in order. nil for a value the setting does not have.
    public static func setting(
        _ setting: Setting, of profile: UserProfile = .basic, to value: Int
    ) -> [WriteRequest]? {
        guard setting.accepts(value) else { return nil }
        let bytes = [UInt8(value & 0xFF), UInt8(value >> 8)]
        let name = "Store \(setting.logName) = \(value)"
        switch setting {
        case .profile(let item):
            return [WriteRequest(name, 0x54, [profile.rawValue, item.rawValue] + bytes)]
        case .common(let item):
            // The first applies at once, the second survives a power cut.
            return [
                WriteRequest(name, 0x0B, [item.rawValue] + bytes),
                WriteRequest(name, 0x52, [item.rawValue] + bytes)
            ]
        case .lightWindow(let item):
            return [WriteRequest(name, 0x58, [item.rawValue] + bytes + [0, 0])]
        }
    }
}
