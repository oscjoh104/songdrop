import Foundation

/// The cloud folder that carries songs between the computers.
public enum SyncService: String, Codable, CaseIterable, Identifiable, Sendable {
    case iCloud, oneDrive, googleDrive

    public var id: String { rawValue }

    public var name: String {
        switch self {
        case .iCloud: "iCloud Drive"
        case .oneDrive: "OneDrive"
        case .googleDrive: "Google Drive"
        }
    }

    /// Finds the service's folder on this Mac, or nil when it isn't set up.
    public func detectRoot(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> URL? {
        switch self {
        case .iCloud:
            let url = home.appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs", isDirectory: true)
            return url.isFolder ? url : nil
        case .oneDrive:
            return cloudStorage(home, prefix: "OneDrive").first
        case .googleDrive:
            for account in cloudStorage(home, prefix: "GoogleDrive") {
                let english = account.appendingPathComponent("My Drive", isDirectory: true)
                if english.isFolder { return english }
                // "My Drive" is translated. The other visible folders are shared drives and computers,
                // which don't accept new files at the top level.
                let visible = account.visibleFolders
                if visible.count == 1 { return visible[0] }
            }
            return nil
        }
    }

    private func cloudStorage(_ home: URL, prefix: String) -> [URL] {
        home.appendingPathComponent("Library/CloudStorage", isDirectory: true).visibleFolders
            .filter { $0.lastPathComponent == prefix || $0.lastPathComponent.hasPrefix(prefix + "-") }
    }
}

/// The two folders Songdrop keeps inside a sync service.
public struct SyncFolder: Equatable, Sendable {
    public static let inboxName = "Add songs here"
    public static let songsName = "Songs"

    public let id: String
    public let base: URL
    public var inbox: URL { base.appendingPathComponent(Self.inboxName, isDirectory: true) }
    public var songs: URL { base.appendingPathComponent(Self.songsName, isDirectory: true) }

    public init(id: String, root: URL) {
        self.id = id
        base = root.appendingPathComponent("Songdrop", isDirectory: true)
    }

    public func create() throws {
        for folder in [inbox, songs] {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }
    }
}

extension URL {
    var isFolder: Bool { (try? resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }

    var visibleFolders: [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: self, includingPropertiesForKeys: [.isDirectoryKey], options: .skipsHiddenFiles)) ?? [])
            .filter(\.isFolder).sorted { $0.path < $1.path }
    }
}
