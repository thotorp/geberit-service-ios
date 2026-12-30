import XCTest
@testable import ToiletKit

final class BackupTests: XCTestCase {
    private let made = Date(timeIntervalSince1970: 1_798_000_000)

    private func file(_ values: String, model: String = "meraComfort", version: Int = 1) -> Data {
        Data("""
        {"format":"geberit-service-settings","version":\(version),"model":"\(model)",
        "madeAt":"2026-12-30T17:00:00Z","values":[\(values)]}
        """.utf8)
    }

    func testABackupHoldsAllFiveSetsOfAPersonsSettings() {
        let items = ToiletModel.meraComfort.backupItems(mainRelease: 30)
        XCTAssertEqual(items.count, Set(items).count)
        for profile in UserProfile.allCases {
            XCTAssertTrue(items.contains(StoredSetting(.profile(.analPressure), profile)))
        }
        XCTAssertEqual(items.filter { $0.setting == .common(.waterHardness) }.count, 1)
        XCTAssertTrue(ToiletModel.unknown.backupItems(mainRelease: 30).isEmpty)
    }

    func testDemonstrationModeIsNeverInABackup() {
        for model in ToiletModel.allCases {
            XCTAssertFalse(model.backupItems(mainRelease: 30).contains { $0.setting == .common(.demoMode) })
        }
        XCTAssertThrowsError(try SettingsBackup(data: file(#"{"setting":"demoMode","value":1}"#)))
    }

    func testTheFileGivesTheSameBackupAgain() throws {
        for model in [ToiletModel.meraComfort, .sela, .tumaClassic] {
            let items = model.backupItems(mainRelease: 30)
            let values = Dictionary(uniqueKeysWithValues: items.map { ($0, $0.setting.maximum) })
            let backup = SettingsBackup(model: model, madeAt: made, values: values)
            let data = try backup.data()
            XCTAssertLessThan(data.count, SettingsBackup.maximumBytes)
            XCTAssertEqual(try SettingsBackup(data: data), backup)
        }
    }

    func testAFileSomebodyHasChangedIsTurnedDownAsAWhole() throws {
        let good = #"{"setting":"analPressure","profile":2,"value":4}"#
        XCTAssertEqual(
            try SettingsBackup(data: file(good)).values, [StoredSetting(.profile(.analPressure), .two): 4]
        )
        let bad = [
            "", good + "," + good,
            good + #",{"setting":"analPressure","profile":3,"value":5}"#,
            good + #",{"setting":"analPressure","profile":5,"value":1}"#,
            good + #",{"setting":"analPressure","profile":-1,"value":1}"#,
            good + #",{"setting":"waterHardness","profile":1,"value":1}"#,
            good + #",{"setting":"serialNumber","value":1}"#
        ]
        for values in bad { XCTAssertThrowsError(try SettingsBackup(data: file(values)), values) }
        XCTAssertThrowsError(try SettingsBackup(data: file(good, model: "toaster")))
        XCTAssertThrowsError(try SettingsBackup(data: file(good, version: 2)))
        XCTAssertThrowsError(try SettingsBackup(data: Data("{}".utf8)))
        XCTAssertThrowsError(try SettingsBackup(data: Data(repeating: 32, count: SettingsBackup.maximumBytes + 1)))
    }

    func testTheProfileIsInBothRequests() throws {
        let setting = Setting.profile(.seatTemperature)
        XCTAssertEqual(ReadRequest.setting(setting, of: .three).arguments, [3, 7])
        XCTAssertEqual(ReadRequest.setting(setting).arguments, [0, 7])
        let write = try XCTUnwrap(WriteRequest.setting(setting, of: .four, to: 2))
        XCTAssertEqual(write.map(\.envelope), [Envelope(context: 1, procedure: 0x54, arguments: [4, 7, 2, 0])])
    }

    /// The names are in people's files: changing one makes older backups unreadable.
    func testTheNamesInTheFile() {
        XCTAssertEqual(Set(Setting.all.map(\.logName)), [
            "odourExtraction", "oscillation", "analPressure", "ladyPressure", "analPosition", "ladyPosition",
            "waterTemperature", "seatTemperature", "dryerTemperature", "dryer", "systemFlush", "seatHeating",
            "waterHeating", "dryerFanPower", "waterHardness", "lightBrightness", "lightColour", "lightMode",
            "lidSensorRange", "odourRunOn", "lidOpensByItself", "lidClosesByItself", "demoMode",
            "firstStart", "firstEnd", "secondStart", "secondEnd"
        ])
        XCTAssertEqual(Setting.all.count, 27)
    }
}
