import AppKit
import ServiceManagement
import SongdropCore
import SwiftUI

/// The person's home folder. Tests point SONGDROP_HOME at a made-up one, so real files stay untouched.
let homeFolder = ProcessInfo.processInfo.environment["SONGDROP_HOME"].map { URL(fileURLWithPath: $0, isDirectory: true) }
    ?? FileManager.default.homeDirectoryForCurrentUser
/// Tests get their own settings too.
@MainActor private let settings = ProcessInfo.processInfo.environment["SONGDROP_HOME"] == nil ? UserDefaults.standard : UserDefaults(suiteName: "songdrop-test")!

@MainActor
final class AppModel: ObservableObject {
    @Published private(set) var state = LibraryState()
    @Published private(set) var ignored: [String] = []
    @Published private(set) var folderProblems: [String: String] = [:]
    @Published private(set) var isWorking = false
    @Published var message: String?
    @Published private(set) var service: SyncService?
    @Published private(set) var opensAtLogin = SMAppService.mainApp.status == .enabled
    @Published private(set) var evensOutNewSongs = settings.object(forKey: "evensOutNewSongs") as? Bool ?? true

    let library: Library
    private var isSyncing = false
    private var lastChange: Task<Void, Never>?
    private var timer: Task<Void, Never>?

    init() {
        let music = homeFolder.appendingPathComponent("Music/Songdrop", isDirectory: true)
        let support = homeFolder.appendingPathComponent("Library/Application Support/Songdrop", isDirectory: true)
        do {
            library = try Library(songsFolder: music, supportFolder: support)
        } catch {
            let alert = NSAlert()
            alert.messageText = "Songdrop can't open its library"
            alert.informativeText = "\(error.localizedDescription)\n\nThe library is in \(support.path). Your songs are in \(music.path)."
            alert.runModal()
            exit(1)
        }
        service = settings.string(forKey: "service").flatMap(SyncService.init)
        timer = Task { [weak self] in
            if let self { await library.setEvensOutNewSongs(evensOutNewSongs) }
            while !Task.isCancelled {
                await self?.sync()
                try? await Task.sleep(for: .seconds(5))
            }
        }
    }

    // MARK: Sync folders

    /// The chosen service, plus iCloud Drive, which is how songs reach the iPhone and iPad.
    var folders: [SyncFolder] {
        guard let service else { return [] }
        return (service == .iCloud ? [.iCloud] : [service, .iCloud]).compactMap { folder(for: $0) }
    }

    func folder(for service: SyncService) -> SyncFolder? {
        service.detectRoot(home: homeFolder).map { SyncFolder(id: service.rawValue, root: $0) }
    }

    func choose(_ service: SyncService) {
        self.service = service
        settings.set(service.rawValue, forKey: "service")
        Task { await sync() }
    }

    func sync() async {
        guard !isSyncing, service != nil else { state = await library.state; return }
        isSyncing = true
        defer { isSyncing = false }
        var problems: [String: String] = [:]
        for folder in folders {
            do {
                try folder.create()
                if folder.id == SyncService.iCloud.rawValue { copyShortcuts(to: folder) }
                report(await library.collect(from: folder))
                try await library.publish(to: folder)
            } catch {
                problems[folder.id] = error.localizedDescription
            }
        }
        if let service, folder(for: service) == nil { problems[service.rawValue] = "\(service.name) isn't set up on this Mac." }
        let fresh = await library.state
        if fresh != state { state = fresh }
        let unusable = await library.ignored.values.flatMap { $0 }.sorted()
        if unusable != ignored { ignored = unusable }
        if problems != folderProblems { folderProblems = problems }
    }

    /// Puts the iPhone and iPad shortcuts where the Files app can open them, and replaces them once per version of the app.
    private func copyShortcuts(to folder: SyncFolder) {
        let version = Bundle.main.infoDictionary?["CFBundleVersion"] as? String
        let isNewVersion = version != settings.string(forKey: "shortcutsVersion")
        var isCopied = true
        for name in ["Songdrop iPhone", "Songdrop iPad"] {
            guard let source = Bundle.main.url(forResource: name, withExtension: "shortcut") else { continue }
            let target = folder.base.appendingPathComponent("\(name).shortcut")
            guard isNewVersion || !FileManager.default.fileExists(atPath: target.path) else { continue }
            do { try Data(contentsOf: source).write(to: target, options: .atomic) } catch { isCopied = false }
        }
        if isNewVersion, isCopied { settings.set(version, forKey: "shortcutsVersion") }
    }

    // MARK: Songs

    func add(_ urls: [URL]) {
        let files = urls.flatMap(Self.songs(in:))
        guard !files.isEmpty else { message = "There were no songs in what you added."; return }
        isWorking = true
        Task {
            report(await library.add(files))
            isWorking = false
            state = await library.state
            await sync()
        }
    }

    func pickSongs() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true
        panel.allowedContentTypes = [.audio, .mpeg4Movie]
        panel.prompt = "Add"
        NSApp.activate()
        if panel.runModal() == .OK { add(panel.urls) }
    }

    func save(_ id: UUID, details: SongDetails, undo: UndoManager?) async -> String? {
        await lastChange?.value
        do {
            if state.pending.contains(where: { $0.id == id }) {
                try await library.complete(id, tags: details.tags, evenVolume: details.evenVolume)
            } else {
                let before = await library.details(for: id)
                guard before != details else { return nil }
                try await library.update(id, tags: details.tags, evenVolume: details.evenVolume)
                if let before { allowUndo(id, before: before, after: details, undo) }
            }
            state = await library.state
            Task { await sync() }
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    /// Undoing puts back the details from before, and makes the edit available to redo.
    private func allowUndo(_ id: UUID, before: SongDetails, after: SongDetails, _ undo: UndoManager?) {
        undo?.registerUndo(withTarget: self) { model in
            model.allowUndo(id, before: after, after: before, undo)
            let earlier = model.lastChange
            model.lastChange = Task {
                await earlier?.value
                guard model.state.songs.contains(where: { $0.id == id }) else { model.message = "That song was removed, so its edit can't be undone."; return }
                do { try await model.library.update(id, tags: before.tags, evenVolume: before.evenVolume) } catch { model.message = error.localizedDescription }
                model.state = await model.library.state
                Task { await model.sync() }
            }
        }
        undo?.setActionName("Edit Song")
    }

    func remove(_ id: UUID) {
        Task {
            do { try await library.remove(id, from: SyncService.allCases.compactMap { folder(for: $0) }) } catch { message = error.localizedDescription }
            state = await library.state
        }
    }

    func dismiss(_ problem: Problem) {
        Task {
            await library.dismissProblem(problem.id)
            state = await library.state
        }
    }

    private func report(_ result: AddResult) {
        guard result.duplicates > 0 else { return }
        message = result.duplicates == 1 ? "That song is already in Songdrop, so it wasn't added again."
            : "\(result.duplicates) songs were already in Songdrop, so they weren't added again."
    }

    private static func songs(in url: URL) -> [URL] {
        var isFolder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isFolder) else { return [] }
        guard isFolder.boolValue else { return [url] }
        let contents = FileManager.default.enumerator(at: url, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
        return (contents?.allObjects as? [URL] ?? []).filter(AudioFile.isSupported)
    }

    // MARK: Settings

    func setOpensAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            message = "Couldn't change this setting: \(error.localizedDescription)"
        }
        opensAtLogin = SMAppService.mainApp.status == .enabled
    }

    /// The folder Spotify reads, written the way people paste it.
    var songsPath: String { (library.songsFolder.path as NSString).abbreviatingWithTildeInPath }

    /// Spotify only takes a new folder from its own settings, so this gets everything ready for that.
    func openSpotifyToAddFolder() -> Bool {
        guard let spotify = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.spotify.client") else {
            message = "Spotify isn't installed on this Mac. Get it from spotify.com, then try again."
            return false
        }
        copyToClipboard(songsPath)
        NSWorkspace.shared.openApplication(at: spotify, configuration: NSWorkspace.OpenConfiguration())
        return true
    }

    func setEvensOutNewSongs(_ on: Bool) {
        evensOutNewSongs = on
        settings.set(on, forKey: "evensOutNewSongs")
        Task { await library.setEvensOutNewSongs(on) }
    }

    var status: String {
        if isWorking { return "Adding songs…" }
        guard service != nil else { return "Choose a sync service to begin" }
        if !folderProblems.isEmpty { return "Sync needs attention" }
        let waiting = state.pending.count
        if waiting > 0 { return waiting == 1 ? "1 song needs details" : "\(waiting) songs need details" }
        // Songdrop only knows its copies are in the folder. The service does the uploading.
        return "All songs are in your sync folder"
    }
}
