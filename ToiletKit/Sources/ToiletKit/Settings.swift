/// Settings the toilet keeps for each profile: the basic one and the four users.
public enum ProfileSetting: UInt8, CaseIterable, Sendable {
    case odourExtraction = 0
    case oscillation = 1
    case analPressure = 2
    case ladyPressure = 3
    case analPosition = 4
    case ladyPosition = 5
    case waterTemperature = 6
    case seatTemperature = 7
    case dryerTemperature = 8
    case dryer = 9
    case systemFlush = 10
    case seatHeating = 11
    case waterHeating = 12
    case dryerFanPower = 13
}

/// Settings of the toilet itself.
public enum CommonSetting: UInt8, CaseIterable, Sendable {
    case waterHardness = 0
    case lightBrightness = 1
    case lightColour = 2
    case lightMode = 3
    case lidSensorRange = 4
    case odourRunOn = 5
    case lidOpensByItself = 6
    case lidClosesByItself = 7
    case demoMode = 9
}

/// The hours in which the light of a Sela is on, in minutes after midnight.
public enum LightWindow: UInt8, CaseIterable, Sendable {
    case firstStart = 12
    case firstEnd = 13
    case secondStart = 14
    case secondEnd = 15

    public static let off = 0xFFFF

    /// 06:00 to 08:00 and 21:00 to 23:00.
    public var proposal: Int {
        switch self {
        case .firstStart: return 360
        case .firstEnd: return 480
        case .secondStart: return 1260
        case .secondEnd: return 1380
        }
    }
}

/// Whether the toilet is in a public place. The toilet does not use it itself: the app Geberit
/// Home hides settings and maintenance on a public one.
public enum Registration: UInt8, CaseIterable, Sendable {
    case none = 0, privateUse, publicUse

    public init(answer: [UInt8]) throws {
        guard let first = answer.first, let value = Registration(rawValue: first) else {
            throw ToiletError.unexpectedAnswer
        }
        self = value
    }
}

public enum Setting: Hashable, Sendable {
    case profile(ProfileSetting)
    case common(CommonSetting)
    case lightWindow(LightWindow)

    public static var all: [Setting] {
        ProfileSetting.allCases.map { .profile($0) }
            + CommonSetting.allCases.map { .common($0) }
            + LightWindow.allCases.map { .lightWindow($0) }
    }

    /// The highest value; the lowest is always 0. A temperature of 0 is off.
    public var maximum: Int {
        switch self {
        case .profile(let item):
            switch item {
            case .odourExtraction, .oscillation, .dryer, .systemFlush, .seatHeating, .waterHeating: return 1
            case .analPressure, .ladyPressure, .analPosition, .ladyPosition, .dryerFanPower: return 4
            case .waterTemperature, .seatTemperature, .dryerTemperature: return 5
            }
        case .common(let item):
            switch item {
            case .odourRunOn, .lidOpensByItself, .lidClosesByItself, .demoMode: return 1
            case .waterHardness, .lightMode: return 2
            case .lightBrightness, .lidSensorRange: return 4
            case .lightColour: return 6
            }
        case .lightWindow:
            return 1439
        }
    }

    public func accepts(_ value: Int) -> Bool {
        if case .lightWindow = self, value == LightWindow.off { return true }
        return (0...maximum).contains(value)
    }

    /// Also the name in a backup file.
    var logName: String {
        switch self {
        case .profile(let item): return "\(item)"
        case .common(let item): return "\(item)"
        case .lightWindow(let item): return "\(item)"
        }
    }

    public func value(answer: [UInt8]) throws -> Int {
        let bytes = Bytes(answer)
        let value: Int?
        if case .lightWindow(let item) = self {
            // The number of the setting first, then its value.
            guard bytes.u8(0) == Int(item.rawValue) else { throw ToiletError.unexpectedAnswer }
            value = bytes.u16(1)
        } else {
            value = bytes.u16(0) ?? bytes.u8(0)
        }
        guard let value, accepts(value) else { throw ToiletError.unexpectedAnswer }
        return value
    }
}
