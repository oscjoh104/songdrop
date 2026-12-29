import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import SongdropCore

/// A fresh folder for each test, removed afterwards.
final class Sandbox {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("songdrop-tests-\(UUID().uuidString)")
    init() { try! FileManager.default.createDirectory(at: root, withIntermediateDirectories: true) }
    deinit { try? FileManager.default.removeItem(at: root) }

    func folder(_ name: String) -> URL {
        let url = root.appendingPathComponent(name)
        try! FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    func library() throws -> Library {
        try Library(songsFolder: folder("Music"), supportFolder: folder("Support"))
    }

    /// Valid silent MP3 frames: MPEG-1 Layer III, 128 kbps, 44.1 kHz.
    func mp3(_ name: String, seconds: Double = 3, tags: SongTags? = nil) -> URL {
        let frame = Data([0xFF, 0xFB, 0x90, 0x00]) + Data(count: 413)
        var data = Data()
        for _ in 0..<Int(seconds * 44100 / 1152) { data.append(frame) }
        if let tags { data = ID3.retag(data, with: tags) }
        let url = folder("Input").appendingPathComponent(name)
        try! data.write(to: url)
        return url
    }

    func convert(_ source: URL, to name: String, _ arguments: [String]) throws -> URL {
        let output = folder("Input").appendingPathComponent(name)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/afconvert")
        process.arguments = arguments + [source.path, output.path]
        try process.run()
        process.waitUntilExit()
        try #require(process.terminationStatus == 0)
        return output
    }
}

func image(_ side: Int, type: UTType = .png) -> Data {
    let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    context.setFillColor(CGColor(red: 0.9, green: 0.3, blue: 0.2, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: side, height: side))
    let data = NSMutableData()
    let destination = CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(destination, context.makeImage()!, nil)
    CGImageDestinationFinalize(destination)
    return data as Data
}

let example = SongTags(title: "Blåbærtur 夜", artist: "Øyvind & Åse", album: "Første", cover: image(1600))

@Suite struct TagTests {
    @Test func mp3KeepsAudioAndReadsBack() async throws {
        let box = Sandbox()
        let source = box.mp3("a.mp3", tags: SongTags(title: "Old", artist: "Old", album: "Old"))
        let output = try await AudioFile.finish(source, tags: example, in: box.root)
        #expect(ID3.audioOnly(try Data(contentsOf: output)) == ID3.audioOnly(try Data(contentsOf: source)))
        let (tags, duration) = try await AudioFile.read(output)
        #expect(tags.title == example.title)
        #expect(tags.artist == example.artist)
        #expect(tags.album == example.album)
        #expect(abs(duration - 3) < 0.1)
        let cover = try #require(tags.cover)
        let size = CGImageSourceCreateImageAtIndex(CGImageSourceCreateWithData(cover as CFData, nil)!, 0, nil)!.width
        #expect(size == 1000)
    }

    @Test func oldTagsAtBothEndsAreRemoved() {
        let audio = Data([0xFF, 0xFB, 0x90, 0x00]) + Data(repeating: 7, count: 900)
        let id3v1 = Data("TAG".utf8) + Data(count: 125)
        var ape = Data("APETAGEX".utf8) + Data([0xD0, 0x07, 0, 0])
        ape += Data([UInt8(32 + 10), 0, 0, 0]) + Data(count: 16)
        let file = ID3.tag(for: example) + ID3.tag(for: example) + audio + Data(count: 10) + ape + id3v1
        #expect(ID3.audioOnly(file) == audio)
    }

    @Test(arguments: [
        ("song.wav", ["-f", "WAVE", "-d", "LEI16"]),
        ("song.flac", ["-f", "flac", "-d", "flac"]),
        ("song.m4a", ["-f", "m4af", "-d", "aac"]),
        ("lossless.m4a", ["-f", "m4af", "-d", "alac"]),
        ("mono.aiff", ["-f", "AIFF", "-d", "BEI16@22050", "-c", "1"]),
    ])
    func otherFormatsBecomeTaggedAAC(name: String, arguments: [String]) async throws {
        let box = Sandbox()
        let source = try box.convert(box.mp3("a.mp3"), to: name, arguments)
        let output = try await AudioFile.finish(source, tags: example, in: box.root)
        #expect(output.pathExtension == "m4a")
        let (tags, duration) = try await AudioFile.read(output)
        #expect(tags.title == example.title && tags.artist == example.artist && tags.album == example.album)
        #expect(tags.cover != nil)
        #expect(abs(duration - 3) < 0.2)
    }

    @Test func badFilesAreExplained() async throws {
        let box = Sandbox()
        let fake = box.folder("Input").appendingPathComponent("fake.mp3")
        try Data("not music".utf8).write(to: fake)
        await #expect(throws: SongError.unreadable) { try await AudioFile.read(fake) }
        await #expect(throws: SongError.unsupported("ogg")) { try await AudioFile.read(URL(fileURLWithPath: "/x.ogg")) }
    }

    @Test func fileNames() {
        let tricky = SongTags(title: "What? / Why: \"Now\"...", artist: "AC/DC")
        #expect(FileNaming.fileName(for: tricky, ext: "mp3") == "AC_DC - What_ _ Why_ _Now_.mp3")
        #expect(FileNaming.fileName(for: SongTags(title: "B", artist: "A"), ext: "mp3", taken: ["a - b.MP3"]) == "A - B (2).mp3")
        #expect(SongTags().filled(fromFileName: "Some_Artist - The Song.mp3") == SongTags(title: "The Song", artist: "Some Artist"))
        #expect(SongTags(title: "Kept").filled(fromFileName: "A - B.mp3") == SongTags(title: "Kept", artist: "A"))
    }
}

@Suite struct LibraryTests {
    @Test func songGoesToEveryFolderAsTheSameFile() async throws {
        let box = Sandbox(), library = try box.library()
        let result = await library.add([box.mp3("x.mp3", tags: example)])
        #expect(result.added == 1)
        let one = SyncFolder(id: "iCloud", root: box.folder("iCloud")), two = SyncFolder(id: "oneDrive", root: box.folder("OneDrive"))
        #expect(try await library.publish(to: one) == 1)
        #expect(try await library.publish(to: two) == 1)
        #expect(try await library.publish(to: one) == 0)
        let name = try #require(await library.state.songs.first).fileName
        let local = try Data(contentsOf: library.songsFolder.appendingPathComponent(name))
        #expect(try Data(contentsOf: one.songs.appendingPathComponent(name)) == local)
        #expect(try Data(contentsOf: two.songs.appendingPathComponent(name)) == local)
        #expect(try FileManager.default.contentsOfDirectory(atPath: one.songs.path) == [name])
    }

    @Test func inboxWaitsForTheWholeFileAndKeepsTheOriginal() async throws {
        let box = Sandbox(), library = try box.library()
        let folder = SyncFolder(id: "iCloud", root: box.folder("iCloud"))
        try folder.create()
        let whole = try Data(contentsOf: box.mp3("x.mp3", tags: example))
        let arriving = folder.inbox.appendingPathComponent("from phone.mp3")
        try whole.prefix(whole.count / 2).write(to: arriving)
        #expect(await library.collect(from: folder) == AddResult())
        try whole.write(to: arriving)
        #expect(await library.collect(from: folder) == AddResult())
        #expect(await library.collect(from: folder).added == 1)
        #expect(!FileManager.default.fileExists(atPath: arriving.path))
        #expect(try Data(contentsOf: library.originalsFolder.appendingPathComponent("from phone.mp3")) == whole)
        try Data("hi".utf8).write(to: folder.inbox.appendingPathComponent("notes.txt"))
        _ = await library.collect(from: folder)
        #expect(await library.ignored["iCloud"] == ["notes.txt"])
    }

    @Test func missingDetailsWaitThenGoOut() async throws {
        let box = Sandbox(), library = try box.library()
        let source = box.mp3("Someone - Something.mp3")
        #expect(await library.add([source]).needDetails == 1)
        #expect(await library.state.songs.isEmpty)
        let waiting = try #require(await library.state.pending.first)
        #expect(waiting.tags.title == "Something" && waiting.tags.artist == "Someone")
        try await library.complete(waiting.id, tags: waiting.tags)
        #expect(await library.state.pending.isEmpty)
        #expect(await library.state.songs.first?.title == "Something")
        #expect(FileManager.default.fileExists(atPath: source.path))
    }

    @Test func duplicatesAreSkippedAndBadFilesReported() async throws {
        let box = Sandbox(), library = try box.library()
        let song = box.mp3("x.mp3", tags: example)
        let bad = box.folder("Input").appendingPathComponent("bad.mp3")
        try Data("nope".utf8).write(to: bad)
        let result = await library.add([song, song, bad])
        #expect(result.added == 1 && result.duplicates == 1 && result.failed == 1)
        #expect(await library.state.problems.first?.fileName == "bad.mp3")
    }

    @Test func editsReplaceAndRemovalClearsCopies() async throws {
        let box = Sandbox(), library = try box.library()
        _ = await library.add([box.mp3("x.mp3", tags: example)])
        let folder = SyncFolder(id: "googleDrive", root: box.folder("Drive"))
        try await library.publish(to: folder)
        let song = try #require(await library.state.songs.first)
        var changed = example
        changed.album = "New album"
        try await library.update(song.id, tags: changed)
        #expect(try await library.publish(to: folder) == 1)
        let copies = try FileManager.default.contentsOfDirectory(at: folder.songs, includingPropertiesForKeys: nil)
        #expect(copies.count == 1)
        #expect(try await AudioFile.read(copies[0]).tags.album == "New album")
        let mine = folder.songs.appendingPathComponent("my own.mp3")
        try Data("mine".utf8).write(to: mine)
        try await library.remove(song.id, from: [folder])
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.songs.path) == ["my own.mp3"])
    }

    @Test func libraryIsRemembered() async throws {
        let box = Sandbox()
        _ = await (try box.library()).add([box.mp3("x.mp3", tags: example)])
        #expect(await (try box.library()).state.songs.first?.title == example.title)
    }
}

@Suite struct ServiceTests {
    @Test func foldersAreFound() {
        let box = Sandbox(), home = box.folder("home")
        #expect(SyncService.allCases.allSatisfy { $0.detectRoot(home: home) == nil })
        _ = box.folder("home/Library/Mobile Documents/com~apple~CloudDocs")
        _ = box.folder("home/Library/CloudStorage/OneDrive-Personal")
        _ = box.folder("home/Library/CloudStorage/GoogleDrive-a@example.com/Min disk")
        #expect(SyncService.iCloud.detectRoot(home: home)?.lastPathComponent == "com~apple~CloudDocs")
        #expect(SyncService.oneDrive.detectRoot(home: home)?.lastPathComponent == "OneDrive-Personal")
        #expect(SyncService.googleDrive.detectRoot(home: home)?.lastPathComponent == "Min disk")
        _ = box.folder("home/Library/CloudStorage/GoogleDrive-a@example.com/Shared drives")
        #expect(SyncService.googleDrive.detectRoot(home: home) == nil)
        _ = box.folder("home/Library/CloudStorage/GoogleDrive-a@example.com/My Drive")
        #expect(SyncService.googleDrive.detectRoot(home: home)?.lastPathComponent == "My Drive")
    }
}
