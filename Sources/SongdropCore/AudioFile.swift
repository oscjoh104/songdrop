import AVFoundation
import Foundation
import ImageIO
import UniformTypeIdentifiers

public enum SongError: LocalizedError, Equatable {
    case unsupported(String)
    case protected
    case unreadable
    case conversionFailed(String)

    public var errorDescription: String? {
        switch self {
        case .unsupported(let ext): "Songdrop can't use .\(ext) files. Try MP3, M4A, WAV, AIFF or FLAC."
        case .protected: "This song is copy-protected, so Spotify can't play it."
        case .unreadable: "This file doesn't contain audio that can be read. It may be damaged."
        case .conversionFailed(let why): "The song couldn't be converted: \(why)"
        }
    }
}

public enum AudioFile {
    public static let supportedExtensions: Set<String> = ["mp3", "m4a", "mp4", "aac", "wav", "aif", "aiff", "aifc", "flac", "caf"]

    public static func isSupported(_ url: URL) -> Bool {
        supportedExtensions.contains(url.pathExtension.lowercased())
    }

    /// Reads the details already stored in a file, and its length in seconds.
    public static func read(_ url: URL) async throws -> (tags: SongTags, duration: Double) {
        guard isSupported(url) else { throw SongError.unsupported(url.pathExtension.lowercased()) }
        let asset = AVURLAsset(url: url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
        let tracks: [AVAssetTrack]
        do { tracks = try await asset.loadTracks(withMediaType: .audio) } catch { throw SongError.unreadable }
        guard !tracks.isEmpty else { throw SongError.unreadable }
        if (try? await asset.load(.hasProtectedContent)) == true { throw SongError.protected }
        let duration = (try? await asset.load(.duration).seconds) ?? 0
        guard duration.isFinite, duration > 0 else { throw SongError.unreadable }

        var tags = SongTags()
        let items = (try? await asset.load(.commonMetadata)) ?? []
        for item in items {
            switch item.commonKey {
            case .commonKeyTitle where tags.title.isEmpty: tags.title = (try? await item.load(.stringValue)) ?? ""
            case .commonKeyArtist where tags.artist.isEmpty: tags.artist = (try? await item.load(.stringValue)) ?? ""
            case .commonKeyAlbumName where tags.album.isEmpty: tags.album = (try? await item.load(.stringValue)) ?? ""
            case .commonKeyArtwork where tags.cover == nil: tags.cover = try? await item.load(.dataValue)
            default: break
            }
        }
        return (tags.normalized, duration)
    }

    /// Makes the one finished file that goes to every device. MP3 and AAC audio is kept as it is,
    /// anything else becomes 256 kbps AAC. Returns the file extension used.
    public static func finish(_ source: URL, tags: SongTags, in folder: URL) async throws -> URL {
        var tags = tags.normalized
        tags.cover = tags.cover.flatMap { AudioFile.cover(from: $0) }
        let name = UUID().uuidString
        if source.pathExtension.lowercased() == "mp3" {
            let output = folder.appendingPathComponent(name + ".mp3")
            try ID3.retag(Data(contentsOf: source), with: tags).write(to: output, options: .atomic)
            return output
        }

        var input = source
        let converted = folder.appendingPathComponent(name + "-converted.m4a")
        defer { try? FileManager.default.removeItem(at: converted) }
        let isPlainAAC = await isAAC(source) && ["m4a", "mp4"].contains(source.pathExtension.lowercased())
        if !isPlainAAC {
            try convertToAAC(source, output: converted)
            input = converted
        }
        let output = folder.appendingPathComponent(name + ".m4a")
        guard let export = AVAssetExportSession(asset: AVURLAsset(url: input), presetName: AVAssetExportPresetPassthrough) else {
            throw SongError.conversionFailed("this format isn't supported")
        }
        export.metadata = metadata(for: tags)
        do { try await export.export(to: output, as: .m4a) } catch { throw SongError.conversionFailed(error.localizedDescription) }
        return output
    }

    /// Turns any image into a square-friendly JPEG that isn't larger than Spotify needs.
    public static func cover(from data: Data, maxPixels: Int = 1000) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: maxPixels,
              ] as CFDictionary) else { return nil }
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.88] as CFDictionary)
        return CGImageDestinationFinalize(destination) ? output as Data : nil
    }

    private static func isAAC(_ url: URL) async -> Bool {
        guard let track = try? await AVURLAsset(url: url).loadTracks(withMediaType: .audio).first,
              let format = try? await track.load(.formatDescriptions).first else { return false }
        return [kAudioFormatMPEG4AAC, kAudioFormatMPEG4AAC_HE, kAudioFormatMPEG4AAC_HE_V2].contains(format.mediaSubType.rawValue)
    }

    private static func convertToAAC(_ source: URL, output: URL) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/afconvert")
        process.arguments = ["-f", "m4af", "-d", "aac", "-b", "256000", "-q", "127", source.path, output.path]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        if process.terminationStatus != 0 { // Mono and low sample rates don't allow 256 kbps.
            try? FileManager.default.removeItem(at: output)
            let retry = Process()
            retry.executableURL = process.executableURL
            retry.arguments = ["-f", "m4af", "-d", "aac", "-q", "127", source.path, output.path]
            retry.standardOutput = FileHandle.nullDevice
            retry.standardError = FileHandle.nullDevice
            try retry.run()
            retry.waitUntilExit()
            guard retry.terminationStatus == 0 else { throw SongError.unreadable }
        }
    }

    private static func metadata(for tags: SongTags) -> [AVMetadataItem] {
        var items: [AVMetadataItem] = []
        func add(_ identifier: AVMetadataIdentifier, _ value: (any NSCopying & NSObjectProtocol), type: String? = nil) {
            let item = AVMutableMetadataItem()
            item.identifier = identifier
            item.value = value
            item.dataType = type
            items.append(item)
        }
        add(.iTunesMetadataSongName, tags.title as NSString)
        add(.iTunesMetadataArtist, tags.artist as NSString)
        if !tags.album.isEmpty { add(.iTunesMetadataAlbum, tags.album as NSString) }
        if let cover = tags.cover { add(.iTunesMetadataCoverArt, cover as NSData, type: kCMMetadataBaseDataType_JPEG as String) }
        return items
    }
}
