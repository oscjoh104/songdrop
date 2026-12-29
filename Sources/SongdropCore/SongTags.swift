import Foundation

/// The four details Spotify shows for a local file.
public struct SongTags: Codable, Equatable, Sendable {
    public var title: String
    public var artist: String
    public var album: String
    public var cover: Data?

    public init(title: String = "", artist: String = "", album: String = "", cover: Data? = nil) {
        self.title = title
        self.artist = artist
        self.album = album
        self.cover = cover
    }

    /// Without a title and artist, Spotify can't tell the song apart on another device.
    public var isComplete: Bool { !title.trimmed.isEmpty && !artist.trimmed.isEmpty }

    /// Trimmed and in one Unicode form, so every device sees exactly the same text.
    public var normalized: SongTags {
        SongTags(title: title.trimmed.precomposedStringWithCanonicalMapping,
                 artist: artist.trimmed.precomposedStringWithCanonicalMapping,
                 album: album.trimmed.precomposedStringWithCanonicalMapping,
                 cover: cover)
    }

    /// Fills empty fields from a file name such as "Artist - Title.mp3".
    public func filled(fromFileName name: String) -> SongTags {
        var result = self
        let base = (name as NSString).deletingPathExtension.replacingOccurrences(of: "_", with: " ").trimmed
        if let dash = base.range(of: " - ") {
            if result.artist.trimmed.isEmpty { result.artist = String(base[..<dash.lowerBound]).trimmed }
            if result.title.trimmed.isEmpty { result.title = String(base[dash.upperBound...]).trimmed }
        } else if result.title.trimmed.isEmpty {
            result.title = base
        }
        return result
    }
}

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}

public enum FileNaming {
    /// A name that is valid on macOS, Windows, iOS and all three sync services.
    public static func fileName(for tags: SongTags, ext: String, taken: Set<String> = []) -> String {
        let base = clean("\(tags.artist.trimmed) - \(tags.title.trimmed)")
        let takenLower = Set(taken.map { $0.lowercased() })
        var candidate = "\(base).\(ext)"
        var number = 2
        while takenLower.contains(candidate.lowercased()) {
            candidate = "\(base) (\(number)).\(ext)"
            number += 1
        }
        return candidate
    }

    static func clean(_ raw: String) -> String {
        let forbidden = CharacterSet(charactersIn: "<>:\"/\\|?*").union(.controlCharacters)
        var text = raw.precomposedStringWithCanonicalMapping
            .unicodeScalars.map { forbidden.contains($0) ? "_" : String($0) }.joined()
        while text.utf8.count > 180 { text.removeLast() }
        text = text.trimmingCharacters(in: CharacterSet(charactersIn: " ."))
        return text.isEmpty ? "Song" : text
    }
}
