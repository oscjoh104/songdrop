import AVFoundation
import Foundation
import Testing
@testable import SongdropCore

extension Sandbox {
    /// A steady tone at the given level. Loudness meters are defined to read this as the same number.
    func tone(_ name: String, level: Double, seconds: Double = 5, channels: AVAudioChannelCount = 2) throws -> URL {
        let url = folder("Input").appendingPathComponent(name)
        let format = AVAudioFormat(standardFormatWithSampleRate: 48000, channels: channels)!
        let file = try AVAudioFile(forWriting: url, settings: [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 48000,
                                                               AVNumberOfChannelsKey: channels, AVLinearPCMBitDepthKey: 24])
        let count = AVAudioFrameCount(48000 * seconds)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: count)!
        buffer.frameLength = count
        for channel in 0..<Int(channels) {
            for index in 0..<Int(count) {
                buffer.floatChannelData![channel][index] = Float(pow(10, level / 20) * sin(2 * .pi * 1000 * Double(index) / 48000))
            }
        }
        try file.write(from: buffer)
        return url
    }
}

/// MP3 frames with changing volume settings: stereo with checksums, then mono at a low sample rate.
func variedMP3(checked: Bool = true, frames: Int = 120) -> Data {
    var data = Data()
    for index in 0..<frames {
        var frame = [UInt8](repeating: 0, count: 417)
        frame.replaceSubrange(0..<4, with: [0xFF, checked ? 0xFA : 0xFB, 0x90, 0x40])
        let side = checked ? 6 : 4
        for part in 0..<4 {
            let value = index % 10 == 0 ? 3 : 150 + (index * 7 + part * 13) % 60, bit = side * 8 + 20 + part * 59 + 21
            let pair = value << (8 - bit % 8)
            frame[bit / 8] |= UInt8(pair >> 8)
            frame[bit / 8 + 1] |= UInt8(pair & 0xFF)
        }
        data.append(contentsOf: frame)
    }
    return data
}

let realMP3 = URL(fileURLWithPath: "/System/Library/PrivateFrameworks/PersonalAudio.framework/Versions/A/Resources/Enrollment_1.mp3")

@Suite struct VolumeTests {
    @Test func loudnessMatchesTheStandard() throws {
        let box = Sandbox()
        #expect(try abs(Loudness.measure(box.tone("a.wav", level: -23)).lufs + 23) < 0.1)
        #expect(try abs(Loudness.measure(box.tone("b.wav", level: -33)).lufs + 33) < 0.1)
        #expect(try abs(Loudness.measure(box.tone("c.wav", level: -23, channels: 1)).lufs + 23) < 0.1)
        #expect(Loudness(lufs: -8, peak: 1).gain == -6)
        #expect(Loudness(lufs: -20, peak: 0.25).gain == 6)
        #expect(Loudness(lufs: -20, peak: 1).gain == 0)
        #expect(Loudness(lufs: -.infinity, peak: 0).gain == 0)
    }

    @Test(arguments: [true, false]) func mp3VolumeIsUndoneExactly(checked: Bool) throws {
        // The first pass gives the made-up frames the right checksums.
        let start = try #require(MP3Volume.adjust(variedMP3(checked: checked), steps: 1)).audio
        for steps in [-5, 4] {
            let changed = try #require(MP3Volume.adjust(start, steps: steps))
            #expect(changed.steps == steps && changed.audio != start && changed.audio.count == start.count)
            #expect(try #require(MP3Volume.adjust(changed.audio, steps: -steps)).audio == start)
        }
        #expect(try #require(MP3Volume.adjust(start, steps: 200)).steps < 60)
        #expect(MP3Volume.adjust(Data("not music at all".utf8), steps: 2) == nil)
    }

    @Test(.enabled(if: FileManager.default.fileExists(atPath: realMP3.path)))
    func realMP3ChangesByTheRightAmount() async throws {
        let box = Sandbox(), before = try Loudness.measure(realMP3)
        for gain in [-6.0, -3.0] {
            let output = try await AudioFile.finish(realMP3, tags: example, gain: gain, in: box.root)
            let after = try Loudness.measure(output)
            #expect(abs(after.lufs - before.lufs - gain) < 0.1)
            #expect(ID3.volume(in: try Data(contentsOf: output)) == Int(gain / 1.5))
            let back = try await AudioFile.finish(output, tags: example, gain: -gain, in: box.root)
            #expect(ID3.audioOnly(try Data(contentsOf: back)) == ID3.audioOnly(try Data(contentsOf: realMP3)))
            #expect(ID3.volume(in: try Data(contentsOf: back)) == 0)
        }
    }

    @Test func otherFilesAreEvenedOutAndCanGoBack() async throws {
        let box = Sandbox(), library = try box.library()
        let source = try box.tone("Someone - Tone.wav", level: -20)
        _ = await library.add([source])
        let waiting = try #require(await library.state.pending.first)
        try await library.complete(waiting.id, tags: waiting.tags)
        var song = try #require(await library.state.songs.first)
        let file = library.songsFolder.appendingPathComponent(song.fileName)
        #expect(song.evenVolume == true && abs(song.volume! - 6) < 0.2)
        #expect(try abs(Loudness.measure(file).lufs + 14) < 0.3)
        try await library.update(song.id, tags: example, evenVolume: false)
        #expect(try abs(Loudness.measure(file).lufs + 20) < 0.3)
        #expect(try await AudioFile.read(file).tags.title == example.title)
        try await library.update(song.id, tags: example, evenVolume: true)
        song = try #require(await library.state.songs.first)
        #expect(song.evenVolume == true)
        #expect(try abs(Loudness.measure(file).lufs + 14) < 0.3)
        try await library.update(song.id, tags: waiting.tags)
        #expect(try abs(Loudness.measure(file).lufs + 14) < 0.3)
    }

    @Test func volumeIsLeftAloneWhenTurnedOff() async throws {
        let box = Sandbox(), library = try box.library()
        await library.setEvensOutNewSongs(false)
        _ = await library.add([try box.tone("Someone - Tone.wav", level: -20)])
        let waiting = try #require(await library.state.pending.first)
        try await library.complete(waiting.id, tags: waiting.tags)
        let song = try #require(await library.state.songs.first)
        #expect(song.evenVolume == false)
        #expect(try abs(Loudness.measure(library.songsFolder.appendingPathComponent(song.fileName)).lufs + 20) < 0.3)
    }

    @Test func changedFilesNeverKeepTheirSize() async throws {
        let box = Sandbox(), library = try box.library()
        let sources = [box.mp3("x.mp3", tags: SongTags(title: "Hallo", artist: "A")), try box.convert(box.mp3("y.mp3"), to: "A - Hallo.m4a", ["-f", "m4af", "-d", "aac"])]
        _ = await library.add(sources)
        let waiting = try #require(await library.state.pending.first)
        try await library.complete(waiting.id, tags: SongTags(title: "Hallo", artist: "B"))
        for song in await library.state.songs {
            let file = library.songsFolder.appendingPathComponent(song.fileName), before = try Data(contentsOf: file).count
            try await library.update(song.id, tags: SongTags(title: "Hello", artist: song.artist))
            #expect(try Data(contentsOf: file).count != before)
            #expect(try await AudioFile.read(file).tags.title == "Hello")
        }
    }

    @Test func firstDetailsAreKept() async throws {
        let box = Sandbox(), library = try box.library()
        _ = await library.add([box.mp3("x.mp3", tags: example)])
        let song = try #require(await library.state.songs.first)
        #expect(await library.firstDetails(for: song.id) == nil)
        let start = try #require(await library.details(for: song.id))
        try await library.update(song.id, tags: SongTags(title: "Two", artist: "B"))
        try await library.update(song.id, tags: SongTags(title: "Three", artist: "C"))
        #expect(await library.firstDetails(for: song.id) == start.tags)
        try await library.update(song.id, tags: start.tags, evenVolume: start.evenVolume)
        #expect(await library.details(for: song.id) == start)
    }
}
