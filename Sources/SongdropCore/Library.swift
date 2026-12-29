import Foundation

public struct Song: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public var fileName: String
    public var title: String
    public var artist: String
    public var album: String
    public var duration: Double
    public var hasCover: Bool
    public var addedAt: Date
    /// Goes up when details change, so changed songs are copied out again.
    public var version: Int
    /// Which version each sync folder has.
    public var published: [String: Int]
    /// Whether the song is brought to the same loudness as the others, and how many decibels that took.
    public var evenVolume: Bool? = nil
    public var volume: Double? = nil
}

/// Everything about a song that can be edited, and so undone.
public struct SongDetails: Equatable, Sendable {
    public var tags: SongTags
    public var evenVolume: Bool

    public init(tags: SongTags = SongTags(), evenVolume: Bool = false) {
        self.tags = tags
        self.evenVolume = evenVolume
    }
}

/// A song that needs a title or artist before it can go out.
public struct PendingSong: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public var originalName: String
    public var storedName: String
    public var tags: SongTags
    public var duration: Double
}

public struct Problem: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public var fileName: String
    public var message: String
}

public struct LibraryState: Codable, Equatable, Sendable {
    public var songs: [Song] = []
    public var pending: [PendingSong] = []
    public var problems: [Problem] = []
    public init() {}
}

public struct AddResult: Equatable, Sendable {
    public var added = 0, updated = 0, needDetails = 0, duplicates = 0, failed = 0
    public init() {}
}

/// Owns the finished songs on this Mac and copies them out to the sync folders.
/// This Mac's folder is always the original; the sync folders only ever receive copies.
public actor Library {
    public nonisolated let songsFolder: URL
    public nonisolated let originalsFolder: URL
    private let supportFolder: URL
    private var pendingFolder: URL { supportFolder.appendingPathComponent("Waiting", isDirectory: true) }
    private var stateFile: URL { supportFolder.appendingPathComponent("library.json") }
    /// The details each edited song had at first, and AAC songs at their own volume.
    private var beforeFolder: URL { supportFolder.appendingPathComponent("Before changes", isDirectory: true) }
    /// Whether new songs are brought to the same loudness.
    public var evensOutNewSongs = true
    private var inboxSizes: [String: Int] = [:]
    /// Files in the inboxes that Songdrop can't use, by sync folder. They stay where they are.
    public private(set) var ignored: [String: [String]] = [:]
    public private(set) var state = LibraryState()

    public init(songsFolder: URL, supportFolder: URL) throws {
        self.songsFolder = songsFolder
        self.supportFolder = supportFolder
        originalsFolder = supportFolder.appendingPathComponent("Originals", isDirectory: true)
        for folder in [songsFolder, supportFolder, originalsFolder, supportFolder.appendingPathComponent("Waiting"),
                       supportFolder.appendingPathComponent("Before changes")] {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        let file = supportFolder.appendingPathComponent("library.json")
        if FileManager.default.fileExists(atPath: file.path) {
            state = try JSONDecoder().decode(LibraryState.self, from: Data(contentsOf: file))
        }
    }

    public func setEvensOutNewSongs(_ on: Bool) { evensOutNewSongs = on }

    // MARK: Adding

    /// Adds files the person picked. The files they picked are left where they are.
    public func add(_ urls: [URL]) async -> AddResult {
        var result = AddResult()
        for url in urls {
            await add(url, originalName: url.lastPathComponent, result: &result)
        }
        save()
        return result
    }

    /// Picks up songs that arrived in a sync folder from another device. A file is only taken once
    /// its size has stayed the same between two checks, so half-synced files are left alone.
    public func collect(from folder: SyncFolder) async -> AddResult {
        var result = AddResult()
        let keys: [URLResourceKey] = [.fileSizeKey, .isRegularFileKey]
        let files = (try? FileManager.default.contentsOfDirectory(at: folder.inbox, includingPropertiesForKeys: keys, options: .skipsHiddenFiles)) ?? []
        var seen: [String: Int] = [:]
        ignored[folder.id] = files.filter { !$0.isFolder && !AudioFile.isSupported($0) }.map(\.lastPathComponent).sorted()
        for file in files {
            guard let values = try? file.resourceValues(forKeys: Set(keys)), values.isRegularFile == true, let size = values.fileSize, size > 0 else { continue }
            guard AudioFile.isSupported(file) else { continue }
            guard inboxSizes[file.path] == size else { seen[file.path] = size; continue }
            do {
                // Keep the original on this Mac before taking it out of the shared folder.
                let kept = originalsFolder.appendingPathComponent(uniqueName(file.lastPathComponent, in: originalsFolder))
                try FileManager.default.copyItem(at: file, to: kept)
                guard (try? kept.resourceValues(forKeys: [.fileSizeKey]).fileSize) == size else {
                    try? FileManager.default.removeItem(at: kept)
                    seen[file.path] = size
                    continue
                }
                await add(kept, originalName: file.lastPathComponent, isFromInbox: true, result: &result)
                try FileManager.default.removeItem(at: file)
            } catch {
                seen[file.path] = size
            }
        }
        inboxSizes = inboxSizes.filter { !$0.key.hasPrefix(folder.inbox.path + "/") }.merging(seen) { $1 }
        if result != AddResult() { save() }
        return result
    }

    private func add(_ url: URL, originalName: String, isFromInbox: Bool = false, result: inout AddResult) async {
        do {
            let (tags, duration) = try await AudioFile.read(url)
            if tags.isComplete {
                if isFromInbox, let song = editedSong(originalName, duration: duration) {
                    if try await takeEdit(of: song, from: url, tags: tags) { result.updated += 1 } else { result.duplicates += 1 }
                    return
                }
                if isDuplicate(tags, duration: duration) { result.duplicates += 1; return }
                try await release(url, tags: tags, evenVolume: evensOutNewSongs)
                result.added += 1
            } else {
                let id = UUID()
                let stored = "\(id.uuidString).\(url.pathExtension.lowercased())"
                try FileManager.default.copyItem(at: url, to: pendingFolder.appendingPathComponent(stored))
                state.pending.append(PendingSong(id: id, originalName: originalName, storedName: stored,
                                                 tags: tags.filled(fromFileName: originalName), duration: duration))
                result.needDetails += 1
            }
        } catch {
            state.problems.append(Problem(id: UUID(), fileName: originalName, message: error.localizedDescription))
            result.failed += 1
        }
    }

    public func isDuplicate(_ tags: SongTags, duration: Double) -> Bool {
        state.songs.contains {
            $0.title.caseInsensitiveCompare(tags.title) == .orderedSame
                && $0.artist.caseInsensitiveCompare(tags.artist) == .orderedSame
                && $0.album.caseInsensitiveCompare(tags.album) == .orderedSame
                && abs($0.duration - duration) < 2
        }
    }

    /// A finished song that comes back through the inbox under its own name was edited in the browser.
    private func editedSong(_ name: String, duration: Double) -> Song? {
        // Browsers and the Files app add a number when the name is taken.
        let plain = name.precomposedStringWithCanonicalMapping
        let base = (plain as NSString).deletingPathExtension.replacing(#/ (\(\d+\)|\d+)$/#, with: "")
        let names = [plain, "\(base).\((plain as NSString).pathExtension)"]
        return names.lazy.compactMap { name in self.state.songs.first { $0.fileName == name && abs($0.duration - duration) < 2 } }.first
    }

    /// Returns false when nothing was changed.
    private func takeEdit(of song: Song, from url: URL, tags: SongTags) async throws -> Bool {
        let current = songsFolder.appendingPathComponent(song.fileName)
        let isMP3 = current.pathExtension.lowercased() == "mp3"
        if let now = try? await AudioFile.read(current).tags, now == tags {
            let same = try !isMP3 || ID3.audioOnly(Data(contentsOf: current)) == ID3.audioOnly(Data(contentsOf: url))
            if same { return false }
        }
        await keepFirstDetails(of: song)
        let finished = try await AudioFile.finish(url, tags: tags, in: supportFolder)
        // Only MP3s can be turned up or down in the browser.
        let steps = isMP3 ? ID3.volume(in: try Data(contentsOf: finished)) : 0
        try await replace(song, with: finished, evenVolume: isMP3 ? steps != 0 : song.evenVolume ?? false,
                          volume: isMP3 ? Double(steps) * MP3Volume.decibelsPerStep : song.volume ?? 0)
        return true
    }

    private func release(_ source: URL, tags: SongTags, evenVolume: Bool) async throws {
        let id = UUID(), isMP3 = source.pathExtension.lowercased() == "mp3"
        let gain = evenVolume ? evenGain(for: source) : 0
        let finished = try await AudioFile.finish(source, tags: tags, gain: gain, in: supportFolder)
        defer { try? FileManager.default.removeItem(at: finished) }
        if gain != 0, !isMP3 { // An MP3 can be turned back. Other songs need a copy at their own volume.
            let plain = try await AudioFile.finish(source, tags: tags, in: supportFolder)
            try FileManager.default.moveItem(at: plain, to: ownVolumeFile(id))
        }
        let steps = isMP3 ? ID3.volume(in: try Data(contentsOf: finished)) : 0
        let (final, duration) = try await AudioFile.read(finished)
        let name = FileNaming.fileName(for: final, ext: finished.pathExtension, taken: takenNames())
        try FileManager.default.moveItem(at: finished, to: songsFolder.appendingPathComponent(name))
        state.songs.insert(Song(id: id, fileName: name, title: final.title, artist: final.artist, album: final.album,
                                duration: duration, hasCover: final.cover != nil, addedAt: Date(), version: 1, published: [:],
                                evenVolume: evenVolume || steps != 0, volume: isMP3 ? Double(steps) * MP3Volume.decibelsPerStep : gain), at: 0)
    }

    /// Less than a decibel can't be heard, so AAC isn't made again for that.
    private func evenGain(for url: URL) -> Double {
        let gain = (try? Loudness.measure(url).gain) ?? 0
        return url.pathExtension.lowercased() == "mp3" || abs(gain) >= 1 ? gain : 0
    }

    private func ownVolumeFile(_ id: UUID) -> URL { beforeFolder.appendingPathComponent("\(id.uuidString).m4a") }
    private func firstDetailsFile(_ id: UUID) -> URL { beforeFolder.appendingPathComponent("\(id.uuidString).json") }

    // MARK: Editing

    /// Gives a waiting song its details and sends it out.
    public func complete(_ id: UUID, tags: SongTags, evenVolume: Bool? = nil) async throws {
        guard tags.isComplete, let index = state.pending.firstIndex(where: { $0.id == id }) else { return }
        let source = pendingFolder.appendingPathComponent(state.pending[index].storedName)
        try await release(source, tags: tags, evenVolume: evenVolume ?? evensOutNewSongs)
        state.pending.removeAll { $0.id == id }
        try? FileManager.default.removeItem(at: source)
        save()
    }

    /// Changes a released song. The file name stays, so every copy is replaced rather than doubled.
    public func update(_ id: UUID, tags: SongTags, evenVolume: Bool? = nil) async throws {
        guard tags.isComplete, let song = state.songs.first(where: { $0.id == id }) else { return }
        await keepFirstDetails(of: song)
        let current = songsFolder.appendingPathComponent(song.fileName), own = ownVolumeFile(id)
        let isMP3 = current.pathExtension.lowercased() == "mp3"
        let wasEven = song.evenVolume ?? false, isEven = evenVolume ?? wasEven
        var source = current, gain = 0.0, volume = song.volume ?? 0
        if isEven, !wasEven {
            gain = evenGain(for: current)
            volume = gain
            if gain != 0, !isMP3 {
                try? FileManager.default.removeItem(at: own)
                try FileManager.default.copyItem(at: current, to: own)
            }
        } else if !isEven, wasEven {
            if isMP3 { gain = -volume } else if FileManager.default.fileExists(atPath: own.path) { source = own }
            volume = 0
        }
        let finished = try await AudioFile.finish(source, tags: tags, gain: gain, in: supportFolder)
        if isMP3 { volume = Double(ID3.volume(in: try Data(contentsOf: finished))) * MP3Volume.decibelsPerStep }
        try await replace(song, with: finished, evenVolume: isEven, volume: volume)
        if !isEven { try? FileManager.default.removeItem(at: own) }
    }

    /// The song's details before its first edit, or nil if it was never edited.
    public func firstDetails(for id: UUID) -> SongTags? {
        (try? Data(contentsOf: firstDetailsFile(id))).flatMap { try? JSONDecoder().decode(SongTags.self, from: $0) }
    }

    private func keepFirstDetails(of song: Song) async {
        let file = firstDetailsFile(song.id)
        guard !FileManager.default.fileExists(atPath: file.path), let tags = await tags(for: song.id) else { return }
        try? JSONEncoder().encode(tags).write(to: file, options: .atomic)
    }

    private func replace(_ song: Song, with finished: URL, evenVolume: Bool, volume: Double) async throws {
        defer { try? FileManager.default.removeItem(at: finished) }
        let current = songsFolder.appendingPathComponent(song.fileName)
        func size(_ url: URL) -> Int? { (try? FileManager.default.attributesOfItem(atPath: url.path)[.size]) as? Int }
        if size(finished) == size(current) { try AudioFile.pad(finished) }
        let (final, duration) = try await AudioFile.read(finished)
        _ = try FileManager.default.replaceItemAt(current, withItemAt: finished)
        guard let index = state.songs.firstIndex(where: { $0.id == song.id }) else { return }
        state.songs[index].title = final.title
        state.songs[index].artist = final.artist
        state.songs[index].album = final.album
        state.songs[index].hasCover = final.cover != nil
        state.songs[index].duration = duration
        state.songs[index].evenVolume = evenVolume
        state.songs[index].volume = volume
        state.songs[index].version += 1
        save()
    }

    public func tags(for id: UUID) async -> SongTags? {
        if let waiting = state.pending.first(where: { $0.id == id }) { return waiting.tags }
        guard let song = state.songs.first(where: { $0.id == id }) else { return nil }
        return try? await AudioFile.read(songsFolder.appendingPathComponent(song.fileName)).tags
    }

    public func details(for id: UUID) async -> SongDetails? {
        guard let tags = await tags(for: id) else { return nil }
        return SongDetails(tags: tags, evenVolume: state.songs.first { $0.id == id }.map { $0.evenVolume ?? false } ?? evensOutNewSongs)
    }

    /// Moves the song to the Trash here, and takes the copies out of the given sync folders.
    public func remove(_ id: UUID, from folders: [SyncFolder]) throws {
        if let waiting = state.pending.first(where: { $0.id == id }) {
            try? FileManager.default.trashItem(at: pendingFolder.appendingPathComponent(waiting.storedName), resultingItemURL: nil)
            state.pending.removeAll { $0.id == id }
        } else if let song = state.songs.first(where: { $0.id == id }) {
            let file = songsFolder.appendingPathComponent(song.fileName)
            if FileManager.default.fileExists(atPath: file.path) { try FileManager.default.trashItem(at: file, resultingItemURL: nil) }
            for folder in folders where song.published[folder.id] != nil {
                try? FileManager.default.removeItem(at: folder.songs.appendingPathComponent(song.fileName))
            }
            state.songs.removeAll { $0.id == id }
            for file in [ownVolumeFile(id), firstDetailsFile(id)] { try? FileManager.default.removeItem(at: file) }
        }
        save()
    }

    public func dismissProblem(_ id: UUID) {
        state.problems.removeAll { $0.id == id }
        save()
    }

    // MARK: Sending out

    /// Copies new and changed songs to a sync folder. Files Songdrop didn't make are never deleted.
    @discardableResult
    public func publish(to folder: SyncFolder) throws -> Int {
        try folder.create()
        let present = Set(try FileManager.default.contentsOfDirectory(atPath: folder.songs.path).map { $0.precomposedStringWithCanonicalMapping })
        var copied = 0
        defer { if copied > 0 { save() } }
        for index in state.songs.indices {
            let song = state.songs[index]
            if song.published[folder.id] == song.version, present.contains(song.fileName) { continue }
            let source = songsFolder.appendingPathComponent(song.fileName)
            guard FileManager.default.fileExists(atPath: source.path) else { continue }
            let target = folder.songs.appendingPathComponent(song.fileName)
            // Copy under a hidden name first, so other devices never see half a song.
            let partial = folder.songs.appendingPathComponent(".songdrop-\(song.id.uuidString)")
            try? FileManager.default.removeItem(at: partial)
            try FileManager.default.copyItem(at: source, to: partial)
            do {
                if song.published[folder.id] == nil, FileManager.default.fileExists(atPath: target.path) {
                    // Something else is already there under this name. Keep it in the Trash.
                    try FileManager.default.trashItem(at: target, resultingItemURL: nil)
                }
                if FileManager.default.fileExists(atPath: target.path) {
                    _ = try FileManager.default.replaceItemAt(target, withItemAt: partial)
                } else {
                    try FileManager.default.moveItem(at: partial, to: target)
                }
            } catch {
                try? FileManager.default.removeItem(at: partial)
                throw error
            }
            state.songs[index].published[folder.id] = song.version
            copied += 1
        }
        return copied
    }

    // MARK: Helpers

    private func takenNames() -> Set<String> {
        let onDisk = (try? FileManager.default.contentsOfDirectory(atPath: songsFolder.path)) ?? []
        return Set(state.songs.map(\.fileName)).union(onDisk.map { $0.precomposedStringWithCanonicalMapping })
    }

    private func uniqueName(_ name: String, in folder: URL) -> String {
        guard FileManager.default.fileExists(atPath: folder.appendingPathComponent(name).path) else { return name }
        let base = (name as NSString).deletingPathExtension, ext = (name as NSString).pathExtension
        return "\(base) \(UUID().uuidString.prefix(8)).\(ext)"
    }

    private func save() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try? encoder.encode(state).write(to: stateFile, options: .atomic)
    }
}
