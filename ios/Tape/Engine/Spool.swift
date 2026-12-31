import AVFoundation
import Foundation

/// Every second goes straight into a file as plain sound, so a crash, an empty battery or a call
/// can't lose a lesson. When the lesson ends it's pressed into a small one.
final class Spool {
    let url: URL
    private let h: FileHandle
    private(set) var samples = 0
    private(set) var levels = Data()
    private var sum: Float = 0
    private var n = 0
    var seconds: Double { Double(samples) / Double(Ear.rate) }

    init(_ url: URL) throws {
        self.url = url
        if !FileManager.default.fileExists(atPath: url.path) {
            FileManager.default.createFile(atPath: url.path, contents: nil, attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
        }
        h = try FileHandle(forWritingTo: url)
        samples = Int(try h.seekToEnd()) / 2
    }
    func write(_ x: [Float]) {
        var d = [Int16](repeating: 0, count: x.count)
        for i in x.indices {
            d[i] = Int16(max(-1, min(1, x[i])) * 32767)
            sum += x[i] * x[i]; n += 1
            if n == Ear.rate { levels.append(Self.byte(sum, n)); sum = 0; n = 0 }
        }
        d.withUnsafeBytes { try? h.write(contentsOf: $0) }
        samples += x.count
    }
    func close() { try? h.close() }

    /// Loudness as one byte (−70 to −10 decibels).
    static func byte(_ sum: Float, _ n: Int) -> UInt8 {
        let db = 10 * log10(max(sum / Float(max(1, n)), 1e-9))
        return UInt8(max(0, min(255, (db + 70) / 60 * 255)))
    }
    static func levels(of url: URL) -> Data {
        var out = Data()
        guard let h = try? FileHandle(forReadingFrom: url) else { return out }
        defer { try? h.close() }
        while let d = try? h.read(upToCount: Ear.rate * 2), d.count > 200 {
            var s: Float = 0
            d.withUnsafeBytes { for v in $0.bindMemory(to: Int16.self) { let f = Float(v) / 32768; s += f * f } }
            out.append(byte(s, d.count / 2))
        }
        return out
    }

    /// Plain sound → a small m4a (about 11 MB for a lesson), with the far teacher brought closer.
    /// The plain file only goes when the small one is checked to be whole.
    @discardableResult
    static func press(_ pcm: URL, to m4a: URL) throws -> Double {
        let fmt = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: Double(Ear.rate), channels: 1, interleaved: false)!
        let tmp = m4a.deletingLastPathComponent().appendingPathComponent("pressing-" + m4a.lastPathComponent)
        try? FileManager.default.removeItem(at: tmp)
        let h = try FileHandle(forReadingFrom: pcm)
        defer { try? h.close() }
        var total = 0
        do {
            let f = try AVAudioFile(forWriting: tmp, settings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: Ear.rate, AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 32000],
                                    commonFormat: .pcmFormatFloat32, interleaved: false)
            var gain = Gain(), low = LowCut()
            while let d = try h.read(upToCount: Ear.rate * 4), d.count >= 2 {
                try autoreleasepool {
                    var x = [Float](repeating: 0, count: d.count / 2)
                    d.withUnsafeBytes { p in let s = p.bindMemory(to: Int16.self); for i in x.indices { x[i] = Float(s[i]) / 32768 } }
                    low.apply(&x)
                    gain.apply(&x)
                    let b = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: AVAudioFrameCount(x.count))!
                    b.frameLength = AVAudioFrameCount(x.count)
                    x.withUnsafeBufferPointer { b.floatChannelData![0].update(from: $0.baseAddress!, count: x.count) }
                    try f.write(from: b)
                    total += x.count
                }
            }
        } // closed here
        let want = Double(total) / Double(Ear.rate)
        let check = try AVAudioFile(forReading: tmp)
        let got = Double(check.length) / check.fileFormat.sampleRate
        guard total > 0, abs(got - want) < 1.5 else { throw NSError(domain: "Spool", code: 2) }
        _ = try? FileManager.default.removeItem(at: m4a)
        try FileManager.default.moveItem(at: tmp, to: m4a)
        try? FileManager.default.removeItem(at: pcm)
        return want
    }
}

/// Takes out the rumble (desks, footsteps, the air conditioner).
struct LowCut {
    private var x1: Float = 0, x2: Float = 0, y1: Float = 0, y2: Float = 0
    private let b0: Float, b1: Float, b2: Float, a1: Float, a2: Float
    init(_ hz: Double = 110) {
        let w = 2 * Double.pi * hz / Double(Ear.rate), al = sin(w) / (2 * 0.707), c = cos(w), a0 = 1 + al
        b0 = Float((1 + c) / 2 / a0); b1 = Float(-(1 + c) / a0); b2 = b0
        a1 = Float(-2 * c / a0); a2 = Float((1 - al) / a0)
    }
    mutating func apply(_ x: inout [Float]) {
        for i in x.indices {
            let v = x[i], y = b0 * v + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2
            x2 = x1; x1 = v; y2 = y1; y1 = y
            x[i] = y
        }
    }
}
