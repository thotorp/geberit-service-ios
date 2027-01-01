/// What a toilet has. Which model has what comes from Geberit's own device definitions, as
/// collected by the project barloew/geberit-aquaclean-bridge-for-esp.
public enum Feature: CaseIterable, Sendable {
    case ladyShower, dryer, dryerFanPower, odourExtraction, filter
    case light, lightSchedule, lid, seatTemperature, seatHeatingSwitch, waterHeatingSwitch, systemFlush
    case settings, descaling, armCleaning, twoArms, armPositions, demoMode, statistics, registration
}

public enum ToiletModel: String, CaseIterable, Sendable {
    case meraComfort, meraClassic, meraFloorStanding, sela, tumaComfort, tumaClassic, cama, alba, unknown

    public init(articleNumber: String) {
        if articleNumber.hasPrefix("146.35") {
            self = .alba
            return
        }
        switch articleNumber.prefix(6) {
        case "146.21": self = .meraComfort
        case "146.20": self = .meraClassic
        case "146.24": self = .meraFloorStanding
        case "146.22": self = .sela
        case "146.27", "146.29", "146.31": self = .tumaComfort
        case "146.07", "146.09", "146.32": self = .tumaClassic
        case "146.34", "146.30": self = .cama
        default: self = .unknown
        }
    }

    /// The toilet sends the first five digits of its article number while it waits for a
    /// connection, for example "14621". nil when they are not there.
    public init?(advertisement: [UInt8]) {
        guard advertisement.count >= 5 else { return nil }
        for start in 0...(advertisement.count - 5) {
            let part = advertisement[start..<(start + 5)]
            guard part.allSatisfy({ (0x30...0x39).contains($0) }) else { continue }
            let digits = String(decoding: part, as: UTF8.self)
            guard digits.hasPrefix("146") else { continue }
            self.init(articleNumber: "146." + digits.suffix(2))
            return
        }
        return nil
    }

    /// The Alba speaks another, encrypted language.
    public var canConnect: Bool { self != .alba }

    /// The only model this app has been used on.
    public var isTested: Bool { self == .meraComfort }

    public var isMera: Bool { [.meraComfort, .meraClassic, .meraFloorStanding].contains(self) }
    public var isTuma: Bool { [.tumaComfort, .tumaClassic].contains(self) }

    /// The Tuma Classic counts seconds in use instead of keeping the time.
    public var hasClock: Bool { self != .tumaClassic }

    /// mainRelease: the number in "RS30". Unknown counts as too old, so that a function that
    /// needs a newer firmware stays hidden.
    public func features(mainRelease: Int?) -> Set<Feature> {
        let release = mainRelease ?? 0
        switch self {
        case .meraComfort, .meraClassic, .meraFloorStanding:
            var all: Set<Feature> = [
                .settings, .ladyShower, .dryer, .odourExtraction, .filter, .systemFlush,
                .armCleaning, .twoArms, .demoMode, .statistics, .registration
            ]
            if self == .meraComfort { all.formUnion([.light, .lid, .seatTemperature]) }
            // Older firmware has other descaling steps and no setting for the fan.
            if release >= 18 { all.insert(.descaling) }
            if release >= 20 { all.insert(.dryerFanPower) }
            if release >= 25 { all.insert(.armPositions) }
            return all
        case .sela:
            return [
                .settings, .ladyShower, .light, .lightSchedule, .descaling, .armCleaning, .demoMode, .statistics,
                .registration
            ]
        case .tumaComfort:
            return [
                .settings, .ladyShower, .dryer, .odourExtraction, .filter, .seatTemperature, .seatHeatingSwitch,
                .waterHeatingSwitch, .descaling, .armCleaning, .demoMode, .statistics, .registration
            ]
        case .tumaClassic:
            return [.settings, .waterHeatingSwitch, .descaling, .armCleaning, .statistics, .registration]
        case .cama, .alba, .unknown:
            // Reading only.
            return []
        }
    }

    /// The values that can be changed during a visit, in the order to read them. Each takes a question of
    /// its own, so the ones behind a button come first: a button cannot be used before its value is known.
    public func visitItems(mainRelease: Int?) -> [ProfileSetting] {
        let all: [ProfileSetting] = settings(mainRelease: mainRelease).compactMap { setting in
            guard case .profile(let item) = setting, ![.dryer, .systemFlush, .waterHeating].contains(item) else { return nil }
            return item
        }
        let buttons: [ProfileSetting] = [.oscillation, .odourExtraction, .seatHeating, .seatTemperature]
        return buttons.filter { all.contains($0) } + all.filter { !buttons.contains($0) }
    }

    /// The settings to show, apart from what the toilet itself turns down.
    public func settings(mainRelease: Int?) -> [Setting] {
        let has = features(mainRelease: mainRelease)
        guard has.contains(.settings) else { return [] }
        var all: [Setting] = [
            .profile(.waterTemperature), .profile(.analPosition), .profile(.analPressure), .profile(.oscillation)
        ]
        if has.contains(.systemFlush) { all.append(.profile(.systemFlush)) }
        if has.contains(.waterHeatingSwitch) { all.append(.profile(.waterHeating)) }
        if has.contains(.ladyShower) { all += [.profile(.ladyPosition), .profile(.ladyPressure)] }
        if has.contains(.dryer) { all += [.profile(.dryer), .profile(.dryerTemperature)] }
        if has.contains(.dryerFanPower) { all.append(.profile(.dryerFanPower)) }
        if has.contains(.light) { all += [.common(.lightMode), .common(.lightColour), .common(.lightBrightness)] }
        if has.contains(.lightSchedule) { all += LightWindow.allCases.map { .lightWindow($0) } }
        if has.contains(.odourExtraction) { all += [.profile(.odourExtraction), .common(.odourRunOn)] }
        if has.contains(.lid) {
            all += [.common(.lidOpensByItself), .common(.lidClosesByItself), .common(.lidSensorRange)]
        }
        if has.contains(.seatHeatingSwitch) { all.append(.profile(.seatHeating)) }
        if has.contains(.seatTemperature) { all.append(.profile(.seatTemperature)) }
        all.append(.common(.waterHardness))
        if has.contains(.demoMode) { all.append(.common(.demoMode)) }
        return all
    }
}
