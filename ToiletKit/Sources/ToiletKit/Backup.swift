import Foundation

/// Whose settings: the basic ones, which apply when no user profile is selected, or one of the four users.
public enum UserProfile: UInt8, CaseIterable, Sendable {
    case basic = 0, one, two, three, four
}

/// One stored value of the toilet: a setting, and for the settings of a person also whose.
public struct StoredSetting: Hashable, Sendable {
    public let setting: Setting
    public let profile: UserProfile

    /// Only the settings of a person exist more than once.
    public init(_ setting: Setting, _ profile: UserProfile = .basic) {
        self.setting = setting
        if case .profile = setting { self.profile = profile } else { self.profile = .basic }
    }
}

public extension ToiletModel {
    /// What a backup holds. Demonstration mode stays out: with it the shower can start with
    /// nobody seated, so a backup must never switch it on.
    func backupItems(mainRelease: Int?) -> [StoredSetting] {
        settings(mainRelease: mainRelease).filter { $0 != .common(.demoMode) }.flatMap { setting -> [StoredSetting] in
            guard case .profile = setting else { return [StoredSetting(setting)] }
            return UserProfile.allCases.map { StoredSetting(setting, $0) }
        }
    }
}

public enum BackupError: Error, Equatable {
    /// Not a backup of this app, damaged, or made by a newer version.
    case unreadable
}

/// The settings of a toilet as a file. It holds no serial number, dates or counters, so putting
/// it back cannot change which toilet it is.
public struct SettingsBackup: Equatable, Sendable {
    public static let maximumBytes = 100_000
    private static let format = "geberit-service-settings"
    private static let version = 1

    public let model: ToiletModel
    /// Whole seconds, as in the file.
    public let madeAt: Date
    public let values: [StoredSetting: Int]

    public init(model: ToiletModel, madeAt: Date, values: [StoredSetting: Int]) {
        self.model = model
        self.madeAt = Date(timeIntervalSince1970: madeAt.timeIntervalSince1970.rounded(.down))
        self.values = values
    }

    private struct File: Codable {
        struct Value: Codable {
            let setting: String
            let profile: Int?
            let value: Int
        }

        let format: String
        let version: Int
        let model: String
        let madeAt: Date
        let values: [Value]
    }

    public init(data: Data) throws {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard data.count <= Self.maximumBytes, let file = try? decoder.decode(File.self, from: data),
              file.format == Self.format, file.version == Self.version,
              let model = ToiletModel(rawValue: file.model) else { throw BackupError.unreadable }
        var values: [StoredSetting: Int] = [:]
        for line in file.values {
            // Everything or nothing: a file somebody has changed must not be half used.
            guard let setting = Setting.all.first(where: { $0.logName == line.setting }),
                  setting != .common(.demoMode), setting.accepts(line.value),
                  let number = UInt8(exactly: line.profile ?? 0), let profile = UserProfile(rawValue: number)
            else { throw BackupError.unreadable }
            let item = StoredSetting(setting, profile)
            guard item.profile == profile, values[item] == nil else { throw BackupError.unreadable }
            values[item] = line.value
        }
        guard !values.isEmpty else { throw BackupError.unreadable }
        self.init(model: model, madeAt: file.madeAt, values: values)
    }

    public func data() throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let lines = values.map { item, value -> File.Value in
            var profile: Int?
            if case .profile = item.setting { profile = Int(item.profile.rawValue) }
            return File.Value(setting: item.setting.logName, profile: profile, value: value)
        }
        return try encoder.encode(File(
            format: Self.format, version: Self.version, model: model.rawValue, madeAt: madeAt,
            values: lines.sorted { ($0.profile ?? -1, $0.setting) < ($1.profile ?? -1, $1.setting) }
        ))
    }
}
