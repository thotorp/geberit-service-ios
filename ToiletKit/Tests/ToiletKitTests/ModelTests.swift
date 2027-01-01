import XCTest
@testable import ToiletKit

final class ModelTests: XCTestCase {
    func testArticleNumbers() {
        let known: [(String, ToiletModel)] = [
            ("146.210.11.1", .meraComfort), ("146.200.11.1", .meraClassic), ("146.240.11.1", .meraFloorStanding),
            ("146.220.11.1", .sela), ("146.270.11.1", .tumaComfort), ("146.290.11.1", .tumaComfort),
            ("146.310.11.1", .tumaComfort), ("146.070.11.1", .tumaClassic), ("146.090.11.1", .tumaClassic),
            ("146.320.11.1", .tumaClassic), ("146.340.11.1", .cama), ("146.350.01.1", .alba), ("146.351.01.1", .alba),
            ("146.130.11.1", .unknown), ("", .unknown)
        ]
        for (number, model) in known { XCTAssertEqual(ToiletModel(articleNumber: number), model, number) }
    }

    func testModelFromTheAdvertisement() {
        XCTAssertEqual(ToiletModel(advertisement: [0x55, 1, 0] + Array("14621".utf8)), .meraComfort)
        XCTAssertEqual(ToiletModel(advertisement: Array("14635".utf8)), .alba)
        XCTAssertNil(ToiletModel(advertisement: [1, 2, 3, 4, 5, 6]))
        XCTAssertNil(ToiletModel(advertisement: Array("1462".utf8)))
    }

    func testOnlyTheMeraComfortCountsAsTested() {
        XCTAssertEqual(ToiletModel.allCases.filter(\.isTested), [.meraComfort])
        XCTAssertEqual(ToiletModel.allCases.filter { !$0.canConnect }, [.alba])
    }

    func testValuesBehindAButtonAreReadFirst() {
        XCTAssertEqual(ToiletModel.meraComfort.visitItems(mainRelease: 30), [
            .oscillation, .odourExtraction, .seatTemperature, .waterTemperature, .analPosition, .analPressure,
            .ladyPosition, .ladyPressure, .dryerTemperature, .dryerFanPower
        ])
        XCTAssertEqual(ToiletModel.alba.visitItems(mainRelease: 1), [])
        for model in ToiletModel.allCases {
            let items = model.visitItems(mainRelease: 30)
            XCTAssertEqual(Set(items).count, items.count)
            XCTAssertTrue(Set(items).isDisjoint(with: [.dryer, .systemFlush, .waterHeating]))
        }
    }

    func testWhatEachModelHas() {
        let comfort = ToiletModel.meraComfort.features(mainRelease: 30)
        XCTAssertTrue(comfort.isSuperset(of: [.lid, .light, .seatTemperature, .dryerFanPower, .twoArms, .descaling]))
        XCTAssertTrue(comfort.isDisjoint(with: [.lightSchedule, .seatHeatingSwitch, .waterHeatingSwitch]))
        for model in [ToiletModel.meraClassic, .meraFloorStanding] {
            XCTAssertTrue(model.features(mainRelease: 30).isDisjoint(with: [.lid, .light, .seatTemperature]))
        }
        XCTAssertTrue(ToiletModel.tumaComfort.features(mainRelease: 1).contains(.filter))
        XCTAssertTrue(
            ToiletModel.tumaClassic.features(mainRelease: 1).isDisjoint(with: [.filter, .ladyShower, .dryer, .demoMode])
        )
        let sela = ToiletModel.sela.features(mainRelease: 1)
        XCTAssertTrue(sela.contains(.lightSchedule))
        XCTAssertTrue(sela.isDisjoint(with: [.filter, .twoArms, .dryer, .lid]))
    }

    func testOldFirmwareHidesWhatItMayNotHave() {
        XCTAssertFalse(ToiletModel.meraComfort.features(mainRelease: 17).contains(.descaling))
        XCTAssertFalse(ToiletModel.meraComfort.features(mainRelease: nil).contains(.descaling))
        XCTAssertFalse(ToiletModel.meraComfort.features(mainRelease: 19).contains(.dryerFanPower))
        XCTAssertFalse(ToiletModel.meraComfort.features(mainRelease: 24).contains(.armPositions))
        XCTAssertTrue(ToiletModel.meraClassic.features(mainRelease: 25).contains(.armPositions))
        XCTAssertFalse(ToiletModel.tumaComfort.features(mainRelease: 30).contains(.armPositions))
    }

    /// An unknown toilet is only read.
    func testNothingCanBeChangedOnAnUnknownToilet() {
        for model in [ToiletModel.unknown, .cama, .alba] {
            XCTAssertEqual(model.features(mainRelease: 30), [])
            XCTAssertEqual(model.settings(mainRelease: 30), [])
        }
    }

    func testSettingsFollowTheModel() {
        XCTAssertFalse(ToiletModel.meraComfort.settings(mainRelease: 30).contains(.lightWindow(.firstStart)))
        XCTAssertTrue(ToiletModel.sela.settings(mainRelease: 1).contains(.lightWindow(.firstStart)))
        XCTAssertFalse(ToiletModel.tumaClassic.settings(mainRelease: 1).contains(.profile(.ladyPressure)))
        for model in ToiletModel.allCases {
            let list = model.settings(mainRelease: 30)
            XCTAssertEqual(Set(list).count, list.count, "\(model)")
        }
    }

    func testDescalingSteps() {
        let mera = (0...5).map { DescalingStep($0, model: .meraComfort) }
        XCTAssertEqual(mera, [.idle, .preparing, .waitingForUser, .descaling, .flushing, .unknown(5)])
        let tuma = (0...5).map { DescalingStep($0, model: .tumaClassic) }
        XCTAssertEqual(tuma, [.idle, .descaling, .waitingForUser, .descaling, .waitingAgain, .unknown(5)])
        XCTAssertEqual(mera.map(\.needsUser), [false, false, true, false, false, false])
        XCTAssertEqual(tuma.map(\.needsUser), [false, false, true, false, true, false])
    }
}
