import Foundation

/// Turns an MP3 up or down without converting it. Every piece of an MP3 stores its own volume setting,
/// and moving them all by the same number of steps can be undone exactly.
public enum MP3Volume {
    public static let decibelsPerStep = 1.5
    /// Settings this low are silence. They are left alone, so they can't run out of range.
    private static let silence = 40

    public static func steps(for gain: Double) -> Int {
        let steps = gain / decibelsPerStep
        return Int(steps > 0 ? steps.rounded(.down) : steps.rounded())
    }

    /// Returns the changed audio and how many steps it moved, or nil if this isn't a normal MP3.
    static func adjust(_ audio: Data, steps: Int) -> (audio: Data, steps: Int)? {
        var bytes = [UInt8](audio)
        let frames = frames(in: bytes)
        guard !frames.isEmpty else { return nil }
        var low = 255, high = 0
        for frame in frames {
            for bit in frame.settings {
                let value = read(bytes, bit)
                if value > silence { low = min(low, value); high = max(high, value) }
            }
        }
        guard high > 0 else { return (audio, 0) }
        let steps = min(max(steps, silence + 1 - low), 255 - high)
        guard steps != 0 else { return (audio, 0) }
        for frame in frames {
            for bit in frame.settings {
                let value = read(bytes, bit)
                if value > silence { write(&bytes, bit, value + steps) }
            }
            if frame.hasChecksum { updateChecksum(&bytes, frame) }
        }
        return (Data(bytes), steps)
    }

    private struct Frame {
        var start: Int, sideInfo: Int, sideLength: Int, hasChecksum: Bool
        /// Where each volume setting begins, counted in bits.
        var settings: [Int]
    }

    private struct Header {
        var isVersion1: Bool, version: Int, rate: Int, isMono: Bool, hasChecksum: Bool, length: Int

        init?(_ bytes: [UInt8], _ at: Int) {
            guard at + 4 <= bytes.count, bytes[at] == 0xFF, bytes[at + 1] & 0xE0 == 0xE0 else { return nil }
            version = Int(bytes[at + 1] >> 3) & 3
            let bitrate = Int(bytes[at + 2] >> 4)
            rate = Int(bytes[at + 2] >> 2) & 3
            guard version != 1, (bytes[at + 1] >> 1) & 3 == 1, (1...14).contains(bitrate), rate != 3 else { return nil }
            isVersion1 = version == 3
            let kbps = isVersion1 ? [0, 32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320][bitrate]
                : [0, 8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 144, 160][bitrate]
            let hertz = [44100, 48000, 32000][rate] / (version == 3 ? 1 : version == 2 ? 2 : 4)
            length = (isVersion1 ? 144 : 72) * kbps * 1000 / hertz + (Int(bytes[at + 2] >> 1) & 1)
            isMono = bytes[at + 3] >> 6 == 3
            hasChecksum = bytes[at + 1] & 1 == 0
        }
    }

    private static func frames(in bytes: [UInt8]) -> [Frame] {
        var frames: [Frame] = [], at = 0, isAligned = false
        while at + 4 <= bytes.count {
            guard let header = Header(bytes, at) else { at += 1; isAligned = false; continue }
            if !isAligned { // Bytes that only look like a frame aren't followed by another one.
                let next = at + header.length
                if next + 4 <= bytes.count {
                    guard let after = Header(bytes, next), after.version == header.version, after.rate == header.rate else { at += 1; continue }
                }
            }
            isAligned = true
            let channels = header.isMono ? 1 : 2
            let sideInfo = at + (header.hasChecksum ? 6 : 4)
            let sideLength = header.isVersion1 ? (header.isMono ? 17 : 32) : (header.isMono ? 9 : 17)
            if sideInfo + sideLength <= bytes.count {
                let first = header.isVersion1 ? (header.isMono ? 18 : 20) : (header.isMono ? 9 : 10)
                let size = header.isVersion1 ? 59 : 63
                let count = channels * (header.isVersion1 ? 2 : 1)
                frames.append(Frame(start: at, sideInfo: sideInfo, sideLength: sideLength, hasChecksum: header.hasChecksum,
                                    settings: (0..<count).map { sideInfo * 8 + first + $0 * size + 21 }))
            }
            at += header.length
        }
        return frames
    }

    private static func read(_ bytes: [UInt8], _ bit: Int) -> Int {
        let at = bit / 8, shift = 8 - bit % 8
        return ((Int(bytes[at]) << 8 | Int(bytes[at + 1])) >> shift) & 0xFF
    }

    private static func write(_ bytes: inout [UInt8], _ bit: Int, _ value: Int) {
        let at = bit / 8, shift = 8 - bit % 8
        let pair = ((Int(bytes[at]) << 8 | Int(bytes[at + 1])) & ~(0xFF << shift)) | value << shift
        bytes[at] = UInt8(pair >> 8)
        bytes[at + 1] = UInt8(pair & 0xFF)
    }

    private static func updateChecksum(_ bytes: inout [UInt8], _ frame: Frame) {
        var crc = 0xFFFF
        for index in [frame.start + 2, frame.start + 3] + Array(frame.sideInfo..<(frame.sideInfo + frame.sideLength)) {
            crc ^= Int(bytes[index]) << 8
            for _ in 0..<8 { crc = crc & 0x8000 != 0 ? (crc << 1 ^ 0x8005) & 0xFFFF : crc << 1 }
        }
        bytes[frame.start + 4] = UInt8(crc >> 8)
        bytes[frame.start + 5] = UInt8(crc & 0xFF)
    }
}
