import Foundation
import ToiletKit

struct BackupFile: Identifiable, Equatable {
    let url: URL
    let backup: SettingsBackup
    var id: URL { url }
    /// Made by the app itself just before it put another backup back.
    var isAutomatic: Bool { url.lastPathComponent.hasPrefix(BackupFiles.automaticPrefix) }
}

/// The backups, one file each, in the app's own folder on the phone.
enum BackupFiles {
    static let automaticPrefix = "geberit-before-restore-"
    private static var isDemo = false
    private static var folder: URL {
        (isDemo ? URL.temporaryDirectory : URL.documentsDirectory).appending(path: "Backups", directoryHint: .isDirectory)
    }

    /// The backups of the demo are kept apart, and only as long as it lasts.
    static func use(demo: Bool) -> [BackupFile] {
        isDemo = true
        try? FileManager.default.removeItem(at: folder)
        isDemo = demo
        return all()
    }

    /// Newest first.
    static func all() -> [BackupFile] {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return files
            .compactMap { url in (try? read(url)).map { BackupFile(url: url, backup: $0) } }
            .sorted { $0.backup.madeAt > $1.backup.madeAt }
    }

    /// Also for a file from elsewhere, which iOS lets the app open for a moment.
    static func read(_ url: URL) throws -> SettingsBackup {
        let isOpened = url.startAccessingSecurityScopedResource()
        defer { if isOpened { url.stopAccessingSecurityScopedResource() } }
        let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard size <= SettingsBackup.maximumBytes else { throw BackupError.unreadable }
        return try SettingsBackup(data: Data(contentsOf: url))
    }

    static func save(_ backup: SettingsBackup, isAutomatic: Bool = false) throws {
        guard !all().contains(where: { $0.backup == backup }) else { return }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd-HHmmss"
        let name = (isAutomatic ? automaticPrefix : "geberit-settings-") + "\(formatter.string(from: backup.madeAt))"
        var url = folder.appending(path: "\(name).json")
        // Never over another one, for example one from another toilet of the same second.
        if FileManager.default.fileExists(atPath: url.path) { url = folder.appending(path: "\(name)-\(UUID().uuidString).json") }
        try backup.data().write(to: url, options: .atomic)
    }

    static func delete(_ file: BackupFile) { try? FileManager.default.removeItem(at: file.url) }
}
