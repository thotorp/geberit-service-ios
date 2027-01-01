import SwiftUI
import ToiletKit

/// For the screenshots, which are taken in the simulator: `-page faults` opens that page with a
/// toilet that does not exist. On a phone this is never shown.
enum Example {
    #if targetEnvironment(simulator)
    static let page = UserDefaults.standard.string(forKey: "page")
    #else
    static let page: String? = nil
    #endif
    /// "demo" is the app's own demo, in the real pages.
    static var isShown: Bool { page != nil && page != "demo" }
}

#if targetEnvironment(simulator)
struct ExampleView: View {
    var body: some View {
        switch Example.page {
        case "connect": ConnectView()
        case "maintenance": MaintenanceView()
        case "demomode", "demomode-on": List { DemoSection() }
        case "descaling": DescalingView()
        case "arm": ArmView()
        case "lid": LidView()
        case "calibrate": CalibrationView()
        case "armpos": ArmPositionView()
        case "remote": RemoteView()
        case "report", "report-long", "report-short": ReportView()
        case "filter": FilterView()
        case "backup": BackupView()
        case "statistics": StatisticsView()
        case "faults", "symptoms", "log", "log-set", "log-failed", "log-found": FaultsView()
        case "settings": SettingsView()
        case "guides": GuidesView()
        default: HomeView()
        }
    }
}

/// The answers are built as the toilet sends them, so that they go through the same reading.
extension Example {
    private static func number(_ value: Int, _ bytes: Int) -> [UInt8] {
        (0..<bytes).map { UInt8((value >> ($0 * 8)) & 0xFF) }
    }
    private static func text(_ text: String, _ length: Int) -> [UInt8] {
        let bytes = Array(text.utf8)
        return bytes + [UInt8](repeating: 0, count: length - bytes.count)
    }
    private static func records(_ all: [(Int, Int)]) -> [UInt8] {
        [UInt8(all.count)] + all.flatMap { [UInt8($0.0)] + number($0.1, 4) }
    }
    private static func reading<Value>(_ make: () throws -> Value) -> Reading<Value> {
        do { return .value(try make()) } catch { return .failed("\(error)") }
    }
    private static func daysAgo(_ days: Double) -> Int { Int(Date().timeIntervalSince1970 - days * 86400) }

    static var identification: Reading<Identification> {
        reading {
            try Identification(answer: text("146.210.11.1", 12) + text("HB0000EU000000", 20)
                + text("01.12.2024", 10) + text("AquaClean Mera Comfort", 40))
        }
    }
    static var firmware: Reading<FirmwareVersions> {
        reading { try FirmwareVersions(answer: [1, 1] + text("30", 2) + number(206, 2)) }
    }
    static func status(descalingNumber: Int, isShowering: Bool = false) -> Reading<ToiletStatus> {
        reading {
            try ToiletStatus(answer: records([
                (0, isShowering ? 1 : 0), (1, isShowering ? 1 : 0), (2, 0), (3, 0), (4, descalingNumber), (5, 0), (6, 0), (7, 0)
            ]))
        }
    }
    static var positions: Reading<StoredPositions> {
        reading { try StoredPositions(answer: records([(11, 1), (12, 9), (13, 10), (14, 10)])) }
    }
    static var descaling: Reading<DescalingFigures> {
        reading {
            try DescalingFigures(answer: [0] + number(118, 2) + number(14, 2) + [1]
                + number(daysAgo(62), 4) + number(daysAgo(76), 4) + number(4, 2))
        }
    }
    static var filter: Reading<FilterFigures> {
        reading { try FilterFigures(answer: records([(7, 203), (8, daysAgo(162)), (9, 0), (10, 2)])) }
    }
    static var durations: [UseDurations.Use: UseDurations] {
        func list(_ seconds: [Int]) -> UseDurations {
            UseDurations(answer: (0..<25).flatMap { number(seconds[$0 % seconds.count], 2) })
        }
        return [.visit: list([412, 238, 305]), .analShower: list([48, 35, 41]), .ladyShower: list([32, 24])]
    }
    static var backup: BackupFile {
        let values = ToiletModel.meraComfort.backupItems(mainRelease: 30).map { ($0, ($0.setting.maximum + 1) / 2) }
        return BackupFile(
            url: URL(fileURLWithPath: "/example"),
            backup: SettingsBackup(model: .meraComfort, madeAt: Date(), values: Dictionary(uniqueKeysWithValues: values))
        )
    }
    static var faults: [ErrorEvent] {
        let all: [(Double, Int)] = [(3.2, 0x040B), (19.6, 0x050E), (41.1, 0x040B), (87.4, 0x0709), (102.3, 0x040B)]
        let bytes = all.flatMap { number(daysAgo($0.0), 4) + number($0.1, 2) }
        return (try? History.errors(answer: bytes + [1]).events) ?? []
    }
    /// As many as a toilet keeps, for a report of several pages.
    static var manyFaults: [ErrorEvent] {
        var bytes: [UInt8] = []
        for index in 0..<50 {
            let code: Int = index % 9 == 4 ? 0x0709 : 0x040D
            bytes += number(daysAgo(Double(index) * 0.7), 4)
            bytes += number(code, 2)
        }
        return (try? History.errors(answer: bytes + [1]).events) ?? []
    }
    static var descalings: [DescalingEvent] {
        let bytes = [62, 178, 301, 420].flatMap { number(daysAgo($0), 4) }
        return (try? History.descalings(answer: bytes + [1, 0], kind: .descaling).events) ?? []
    }
}
#else
struct ExampleView: View {
    var body: some View { EmptyView() }
}
#endif
