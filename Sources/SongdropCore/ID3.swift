import Foundation

/// Writes clean ID3v2.3 tags, the version every Spotify app and Windows can read.
public enum ID3 {
    private static let volumeName = "Songdrop volume"

    /// Puts new tags on a file. `volume` notes how many steps the audio was turned up or down, so it can be undone.
    public static func retag(_ file: Data, with tags: SongTags, volume: Int = 0) -> Data {
        var output = tag(for: tags, volume: volume)
        output.append(audioOnly(file))
        return output
    }

    /// The file without ID3v2 at the start, or APEv2 and ID3v1 at the end.
    public static func audioOnly(_ file: Data) -> Data {
        let bytes = Data(file)
        var start = 0
        while bytes.count >= start + 10, bytes[start] == 0x49, bytes[start + 1] == 0x44, bytes[start + 2] == 0x33 {
            let size = (6..<10).reduce(0) { ($0 << 7) | Int(bytes[start + $1] & 0x7F) }
            let footer = bytes[start + 5] & 0x10 != 0 ? 10 : 0
            let next = start + 10 + size + footer
            guard next <= bytes.count else { break }
            start = next
        }
        var end = bytes.count
        if end - start >= 128, bytes[(end - 128)..<(end - 125)] == Data("TAG".utf8) { end -= 128 }
        if end - start >= 32, bytes[(end - 32)..<(end - 24)] == Data("APETAGEX".utf8) {
            let size = (0..<4).reduce(0) { $0 | Int(bytes[end - 20 + $1]) << (8 * $1) }
            let hasHeader = bytes[end - 9] & 0x80 != 0
            let total = size + (hasHeader ? 32 : 0)
            if total >= 32, total <= end - start { end -= total }
        }
        return bytes.subdata(in: start..<end)
    }

    /// How many steps Songdrop has turned this file up or down, here or in the browser.
    public static func volume(in file: Data) -> Int {
        let bytes = [UInt8](file.prefix(10))
        guard bytes.count == 10, bytes.starts(with: Array("ID3".utf8)), bytes[3] == 3 || bytes[3] == 4 else { return 0 }
        func size(_ data: [UInt8], _ at: Int, bits: Int) -> Int { (0..<4).reduce(0) { $0 << bits | Int(data[at + $1]) } }
        let tag = [UInt8](file.dropFirst(10).prefix(size(bytes, 6, bits: 7)))
        var at = 0
        while at + 10 <= tag.count, tag[at] != 0 {
            let length = size(tag, at + 4, bits: bytes[3] == 4 ? 7 : 8)
            guard at + 10 + length <= tag.count else { break }
            if tag[at..<(at + 4)].elementsEqual("TXXX".utf8), length > 1 {
                let parts = String(decoding: tag[(at + 11)..<(at + 10 + length)], as: UTF8.self).split(separator: "\0")
                if parts.count == 2, parts[0] == volumeName { return Int(parts[1]) ?? 0 }
            }
            at += 10 + length
        }
        return 0
    }

    /// Makes a tagged file one byte longer without changing what it says.
    static func pad(_ file: Data) -> Data {
        var file = Data(file)
        guard file.starts(with: Data("ID3".utf8)), file.count > 10 else { return file }
        let size = (6..<10).reduce(0) { $0 << 7 | Int(file[$1]) } + 1
        for (index, shift) in zip(6..<10, [21, 14, 7, 0]) { file[index] = UInt8(size >> shift & 0x7F) }
        file.insert(0, at: 10 + size - 1)
        return file
    }

    static func tag(for tags: SongTags, volume: Int = 0) -> Data {
        var frames = Data()
        for (id, text) in [("TIT2", tags.title), ("TPE1", tags.artist), ("TALB", tags.album)] where !text.isEmpty {
            frames.append(frame(id, body: Data([0x01]) + utf16(text)))
        }
        if let cover = tags.cover {
            let mime = cover.starts(with: [0x89, 0x50, 0x4E, 0x47]) ? "image/png" : "image/jpeg"
            var body = Data([0x00])
            body.append(Data(mime.utf8))
            body.append(contentsOf: [0x00, 0x03, 0x00]) // end of type, "front cover", empty description
            body.append(cover)
            frames.append(frame("APIC", body: body))
        }
        if volume != 0 { frames.append(frame("TXXX", body: Data([0x00]) + Data("\(volumeName)\0\(volume)".utf8))) }
        guard !frames.isEmpty else { return Data() }
        var header = Data("ID3".utf8)
        header.append(contentsOf: [0x03, 0x00, 0x00])
        header.append(contentsOf: [21, 14, 7, 0].map { UInt8((frames.count >> $0) & 0x7F) })
        return header + frames
    }

    private static func frame(_ id: String, body: Data) -> Data {
        var data = Data(id.utf8)
        data.append(contentsOf: [24, 16, 8, 0].map { UInt8((body.count >> $0) & 0xFF) })
        data.append(contentsOf: [0x00, 0x00])
        return data + body
    }

    private static func utf16(_ text: String) -> Data {
        Data([0xFF, 0xFE]) + text.data(using: .utf16LittleEndian)!
    }
}
