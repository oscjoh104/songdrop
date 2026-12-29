import AVFoundation
import Foundation
import JavaScriptCore
import Testing
@testable import SongdropCore

/// Runs the website's own code, so the browser and the Mac app can't drift apart.
final class Browser {
    let context = JSContext()!
    private(set) var error: String?

    init() throws {
        context.exceptionHandler = { [weak self] _, value in self?.error = value?.toString() }
        let script = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../docs/songfile.js")
        context.evaluateScript(try String(contentsOf: script, encoding: .utf8))
        context.evaluateScript("""
        var result, problem;
        const blob = (b) => ({ size: b.length, slice: (from, to) => blob(b.subarray(from, to)), arrayBuffer: async () => b.slice().buffer });
        const flat = (parts, b) => { const all = parts.map((p) => Array.isArray(p) ? b.subarray(p[0], p[1]) : p);
          const out = new Uint8Array(all.reduce((n, p) => n + p.length, 0)); let at = 0; for (const p of all) { out.set(p, at); at += p.length; } return out; };
        """)
    }

    func set(_ name: String, _ data: Data) {
        let bytes = UnsafeMutableRawPointer.allocate(byteCount: max(1, data.count), alignment: 8)
        data.copyBytes(to: bytes.assumingMemoryBound(to: UInt8.self), count: data.count)
        let array = JSObjectMakeTypedArrayWithBytesNoCopy(context.jsGlobalContextRef, kJSTypedArrayTypeUint8Array, bytes, data.count,
                                                          { pointer, _ in pointer?.deallocate() }, nil, nil)
        context.setObject(JSValue(jsValueRef: array, in: context), forKeyedSubscript: name as NSString)
    }

    func run(_ script: String) throws -> JSValue {
        error = nil
        context.evaluateScript("result = problem = undefined; (async () => { \(script) })().then((r) => result = r, (e) => problem = e.code || String(e));")
        if let error { throw SongError.conversionFailed(error) }
        if let problem = context.objectForKeyedSubscript("problem"), !problem.isUndefined { throw SongError.conversionFailed(problem.toString()) }
        return context.objectForKeyedSubscript("result")
    }

    func data(_ script: String) throws -> Data {
        let value = try run(script)
        let pointer = JSObjectGetTypedArrayBytesPtr(context.jsGlobalContextRef, value.jsValueRef, nil)!
        return Data(bytes: pointer, count: JSObjectGetTypedArrayLength(context.jsGlobalContextRef, value.jsValueRef, nil))
    }

    /// Opens a file, changes its details and gives back the new file.
    func edit(_ file: Data, title: String, artist: String, album: String, cover: Data?) throws -> Data {
        set("file", file)
        set("cover", cover ?? Data())
        context.setObject(["title": title, "artist": artist, "album": album], forKeyedSubscript: "tags" as NSString)
        return try data("const song = await SongFile.read(blob(file)); return flat(SongFile.build(song, { ...tags, cover: cover.length ? cover : null }, file.length), file);")
    }
}

func sound(_ url: URL) throws -> [Float] {
    let file = try AVAudioFile(forReading: url)
    let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length))!
    try file.read(into: buffer)
    return Array(UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength)))
}

@Suite struct BrowserTests {
    let cover = AudioFile.cover(from: image(300))!

    @Test func mp3IsTheSameFileAsFromTheMac() throws {
        let box = Sandbox(), browser = try Browser()
        let file = try Data(contentsOf: box.mp3("a.mp3", tags: SongTags(title: "Old", artist: "Old", cover: cover)))
        let made = try browser.edit(file, title: " Blåbærtur 夜🎧 ", artist: "Øyvind & Åse", album: "", cover: cover)
        #expect(made == ID3.retag(file, with: SongTags(title: "Blåbærtur 夜🎧", artist: "Øyvind & Åse", cover: cover)))
        // One letter changed, so the size would stay the same without the extra byte.
        let small = ID3.retag(file, with: SongTags(title: "Hallo", artist: "A"))
        #expect(try browser.edit(small, title: "Hello", artist: "A", album: "", cover: nil) == ID3.pad(ID3.retag(file, with: SongTags(title: "Hello", artist: "A"))))
    }

    @Test func detailsAreReadLikeOnTheMac() throws {
        let box = Sandbox(), browser = try Browser()
        browser.set("file", try Data(contentsOf: box.mp3("a.mp3", tags: SongTags(title: example.title, artist: example.artist, album: example.album, cover: cover))))
        let song = try browser.run("return SongFile.read(blob(file));")
        #expect(song.forProperty("title").toString() == example.title)
        #expect(song.forProperty("artist").toString() == example.artist)
        #expect(song.forProperty("album").toString() == example.album)
        #expect(try browser.data("return (await SongFile.read(blob(file))).cover;") == cover)
    }

    @Test func otherTagVersionsAreRead() throws {
        let browser = try Browser(), audio = variedMP3(frames: 10)
        func frame(_ id: String, _ body: [UInt8], sizeBits: Int = 7) -> Data {
            Data(id.utf8) + Data([3, 2, 1, 0].map { UInt8(body.count >> ($0 * sizeBits) & (1 << sizeBits - 1)) }) + Data([0, 0]) + Data(body)
        }
        func tag(_ version: UInt8, _ body: Data) -> Data {
            Data("ID3".utf8) + Data([version, 0, 0]) + Data([21, 14, 7, 0].map { UInt8(body.count >> $0 & 127) }) + body
        }
        let long = [UInt8]("Långt navn ".utf8) + [UInt8](repeating: 0x61, count: 200)
        let four = tag(4, frame("TIT2", [3] + long) + frame("TPE1", [3] + Array("One\0Two".utf8)))
        let wrongSizes = tag(4, frame("TIT2", [3] + long, sizeBits: 8) + frame("TPE1", [3] + Array("One".utf8), sizeBits: 8))
        let two = tag(2, Data("TT2".utf8) + Data([0, 0, 5, 0]) + Data([0x42, 0x6C, 0xE5, 0x72]) + Data("TP1".utf8) + Data([0, 0, 2, 0, 0x41]))
        let title = String(decoding: long, as: UTF8.self)
        var old = Data("TAG".utf8) + Data("Title".utf8) + Data(count: 25) + Data("Artist".utf8)
        old += Data(count: 128 - old.count)
        for (file, wanted) in [(four + audio, [title, "One, Two"]), (wrongSizes + audio, [title, "One"]), (two + audio, ["Blår", "A"]), (audio + old, ["Title", "Artist"])] {
            browser.set("file", file)
            let song = try browser.run("return SongFile.read(blob(file));")
            #expect([song.forProperty("title").toString(), song.forProperty("artist").toString()] == wanted)
            let made = try browser.edit(file, title: "New", artist: "B", album: "", cover: nil)
            #expect(ID3.audioOnly(made) == audio)
        }
    }

    @Test func volumeWorksLikeOnTheMac() throws {
        let browser = try Browser(), box = Sandbox()
        for (audio, steps) in [(variedMP3(), -4), (variedMP3(checked: false), 3), (Data([1, 0xFF, 0xFB, 0x90]) + variedMP3(), 500)] {
            browser.set("audio", audio)
            let mac = try #require(MP3Volume.adjust(audio, steps: steps))
            #expect(try browser.data("return SongFile.adjust(audio, \(steps)).audio;") == mac.audio)
            #expect(try browser.run("return SongFile.adjust(audio, \(steps)).steps;").toInt32() == Int32(mac.steps))
        }
        let tone = try box.tone("t.wav", level: -20, seconds: 2), mac = try Loudness.measure(tone)
        browser.set("samples", try sound(tone).withUnsafeBufferPointer { Data(buffer: $0) })
        let result = try browser.run("const s = new Float32Array(samples.buffer); return SongFile.measure([s, s], 48000);")
        #expect(abs(result.forProperty("lufs").toDouble() - mac.lufs) < 0.001 && abs(result.forProperty("peak").toDouble() - mac.peak) < 0.001)
        for (lufs, peak) in [(-8.0, 1.0), (-20, 0.25), (-20, 1), (-40, 0.01), (-14.6, 0.5), (-13.3, 0.9)] {
            #expect(try browser.run("return SongFile.stepsToEven({ lufs: \(lufs), peak: \(peak) });").toInt32() == Int32(MP3Volume.steps(for: Loudness(lufs: lufs, peak: peak).gain)))
        }
    }

    @Test(arguments: [false, true]) func m4aKeepsItsSound(tagsFirst: Bool) async throws {
        let box = Sandbox(), browser = try Browser()
        var source = try box.convert(box.tone("t.wav", level: -20), to: "plain.m4a", ["-f", "m4af", "-d", "aac"])
        if tagsFirst {
            let export = AVAssetExportSession(asset: AVURLAsset(url: source), presetName: AVAssetExportPresetPassthrough)!
            export.shouldOptimizeForNetworkUse = true
            source = box.root.appendingPathComponent("first.m4a")
            try await export.export(to: source, as: .m4a)
            let bytes = try Data(contentsOf: source)
            #expect(bytes.range(of: Data("moov".utf8))!.lowerBound < bytes.range(of: Data("mdat".utf8))!.lowerBound)
        }
        let before = try sound(source)
        let first = box.root.appendingPathComponent("one.m4a"), second = box.root.appendingPathComponent("two.m4a")
        try browser.edit(Data(contentsOf: source), title: "Hallo", artist: "Åse", album: "Første", cover: cover).write(to: first)
        try browser.edit(Data(contentsOf: first), title: "Hello", artist: "Åse", album: "Første", cover: cover).write(to: second)
        for (file, title) in [(first, "Hallo"), (second, "Hello")] {
            #expect(try sound(file) == before)
            #expect(try await AudioFile.read(file).tags == SongTags(title: title, artist: "Åse", album: "Første", cover: cover))
        }
        #expect(try Data(contentsOf: first).count != Data(contentsOf: second).count)
        let finished = try await AudioFile.finish(second, tags: example, in: box.root)
        #expect(try sound(finished) == before)
    }

    @Test func filesItCannotUseAreNamed() throws {
        let box = Sandbox(), browser = try Browser()
        let lossless = try box.convert(box.mp3("a.mp3"), to: "l.m4a", ["-f", "m4af", "-d", "alac"])
        for (file, why) in [(try Data(contentsOf: lossless), "lossless"), (Data("not music".utf8), "unreadable"), (try Data(contentsOf: box.tone("t.wav", level: -20, seconds: 1)), "unsupported")] {
            browser.set("file", file)
            #expect(throws: SongError.conversionFailed(why)) { try browser.run("return SongFile.read(blob(file));") }
        }
        browser.context.setObject(["title": "What? / Why: \"Now\"...", "artist": "AC/DC"], forKeyedSubscript: "tags" as NSString)
        #expect(try browser.run("return SongFile.fileName(tags, 'mp3');").toString() == FileNaming.fileName(for: SongTags(title: "What? / Why: \"Now\"...", artist: "AC/DC"), ext: "mp3"))
    }

    @Test func songsFixedInTheBrowserReplaceTheOldOnes() async throws {
        let box = Sandbox(), library = try box.library(), browser = try Browser()
        let folder = SyncFolder(id: "iCloud", root: box.folder("iCloud"))
        try folder.create()
        _ = await library.add([box.mp3("x.mp3", tags: example)])
        let song = try #require(await library.state.songs.first)
        let file = library.songsFolder.appendingPathComponent(song.fileName), start = try Data(contentsOf: file)
        func arrive(_ data: Data, as name: String) async throws -> AddResult {
            try data.write(to: folder.inbox.appendingPathComponent(name))
            _ = await library.collect(from: folder)
            return await library.collect(from: folder)
        }
        #expect(try await arrive(start, as: song.fileName).duplicates == 1)
        let edited = try browser.edit(start, title: "Better", artist: example.artist, album: "", cover: nil)
        #expect(try await arrive(edited, as: song.fileName.replacingOccurrences(of: ".mp3", with: " (1).mp3")).updated == 1)
        let songs = await library.state.songs
        #expect(songs.count == 1 && songs[0].title == "Better" && songs[0].fileName == song.fileName && songs[0].version == 2)
        #expect(await library.firstDetails(for: song.id)?.title == example.title)
    }
}
