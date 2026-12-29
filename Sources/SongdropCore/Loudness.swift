import AVFoundation
import Foundation

/// How loud a song sounds, measured the way streaming services do it (ITU-R BS.1770).
public struct Loudness: Equatable, Sendable {
    /// The level Spotify plays its own songs at.
    public static let target = -14.0

    public var lufs: Double
    /// The highest sample, where 1 is as loud as a file can go.
    public var peak: Double

    /// The change in decibels that brings the song to the target. A quiet song is only turned up
    /// as far as its loudest moment allows, so it never distorts.
    public var gain: Double {
        guard lufs.isFinite, peak > 0 else { return 0 }
        let wanted = min(Self.target - lufs, 12)
        return wanted <= 0 ? wanted : max(0, min(wanted, -1 - 20 * log10(peak)))
    }

    public static func measure(_ url: URL) throws -> Loudness {
        let file = try AVAudioFile(forReading: url)
        let format = file.processingFormat
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 65536) else { throw SongError.unreadable }
        var meter = LoudnessMeter(sampleRate: format.sampleRate, channels: Int(format.channelCount))
        while file.framePosition < file.length {
            try file.read(into: buffer)
            guard buffer.frameLength > 0, let data = buffer.floatChannelData else { break }
            meter.add((0..<Int(format.channelCount)).map { UnsafeBufferPointer(start: data[$0], count: Int(buffer.frameLength)) })
        }
        return meter.result
    }
}

struct LoudnessMeter {
    private struct Filter {
        let b0, b1, b2, a1, a2: Double
        var x1 = 0.0, x2 = 0.0, y1 = 0.0, y2 = 0.0

        mutating func run(_ x: Double) -> Double {
            let y = b0 * x + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2
            x2 = x1; x1 = x; y2 = y1; y1 = y
            return y
        }
    }

    private var filters: [(shelf: Filter, highPass: Filter)]
    private let step: Int
    private var filled = 0
    private var energy = 0.0
    /// Energy in each tenth of a second. Four in a row make one measuring block.
    private var tenths: [Double] = []
    private var peak: Float = 0

    init(sampleRate: Double, channels: Int) {
        var k = tan(.pi * 1681.974450955533 / sampleRate)
        let q = 0.7071752369554196, high = pow(10, 3.999843853973347 / 20), band = pow(high, 0.4996667741545416)
        var a0 = 1 + k / q + k * k
        let shelf = Filter(b0: (high + band * k / q + k * k) / a0, b1: 2 * (k * k - high) / a0, b2: (high - band * k / q + k * k) / a0,
                           a1: 2 * (k * k - 1) / a0, a2: (1 - k / q + k * k) / a0)
        k = tan(.pi * 38.13547087602444 / sampleRate)
        let q2 = 0.5003270373238773
        a0 = 1 + k / q2 + k * k
        let highPass = Filter(b0: 1, b1: -2, b2: 1, a1: 2 * (k * k - 1) / a0, a2: (1 - k / q2 + k * k) / a0)
        filters = Array(repeating: (shelf, highPass), count: channels)
        step = max(1, Int((sampleRate / 10).rounded()))
    }

    mutating func add(_ channels: [UnsafeBufferPointer<Float>]) {
        // One channel plays through both speakers, so it counts twice.
        let weight = channels.count == 1 ? 2.0 : 1.0
        for index in 0..<(channels.first?.count ?? 0) {
            for channel in channels.indices {
                let sample = channels[channel][index]
                peak = max(peak, abs(sample))
                let y = filters[channel].highPass.run(filters[channel].shelf.run(Double(sample)))
                energy += y * y * weight
            }
            filled += 1
            if filled == step {
                tenths.append(energy / Double(step))
                energy = 0
                filled = 0
            }
        }
    }

    var result: Loudness {
        func level(_ energy: Double) -> Double { -0.691 + 10 * log10(energy) }
        func mean(_ values: [Double]) -> Double { values.isEmpty ? 0 : values.reduce(0, +) / Double(values.count) }
        guard tenths.count >= 4 else { return Loudness(lufs: -.infinity, peak: Double(peak)) }
        let blocks = (3..<tenths.count).map { (tenths[$0 - 3] + tenths[$0 - 2] + tenths[$0 - 1] + tenths[$0]) / 4 }
        let audible = blocks.filter { level($0) > -70 }
        let gate = level(mean(audible)) - 10
        return Loudness(lufs: level(mean(audible.filter { level($0) > gate })), peak: Double(peak))
    }
}
