import AVFoundation
import Foundation

/// What happens to the sound, off the main thread: into the file at once, then to the listener.
/// While you watch the words they come as they're said; otherwise in calm batches of 20 seconds,
/// so the phone rests in between.
final class Pipe: @unchecked Sendable {
    private let sound = DispatchQueue(label: "tape.sound", qos: .userInitiated)
    private let listen = DispatchQueue(label: "tape.listen", qos: .utility)
    // on `sound`
    private var spool: Spool?
    private var held: [Float] = []
    private var sum: Float = 0, n = 0
    private var looking = false
    // on `listen`
    private var ear: Ear?
    private var noEar = false
    private var gain = Gain(), low = LowCut()
    private var lines: [Line] = []
    private var show = false
    // called on the main thread
    var onWave: ((UInt8, Double) -> Void)?
    var onWords: (([Line], [Line]) -> Void)?

    func look(_ on: Bool) {
        sound.async { self.looking = on; if on, self.spool != nil { self.push() } }
        listen.async { self.show = on }
    }

    func open(_ url: URL) throws {
        try sound.sync { spool = try Spool(url); held = []; sum = 0; n = 0 }
        listen.async { self.lines = []; self.gain = Gain(); self.low = LowCut(); self.ear?.reset() }
    }
    func take(_ x: [Float]) {
        sound.async {
            guard let s = self.spool else { return } // a break: the sound is dropped
            s.write(x)
            self.held += x
            for v in x {
                self.sum += v * v; self.n += 1
                if self.n >= Ear.rate / 4 {
                    let b = Spool.byte(self.sum, self.n), t = s.seconds
                    self.sum = 0; self.n = 0
                    DispatchQueue.main.async { self.onWave?(b, t) }
                }
            }
            if self.held.count >= (self.looking ? 5120 : Ear.rate * 20) { self.push() }
        }
    }
    private func push() {
        let x = held; held = []
        guard !x.isEmpty else { return }
        listen.async { self.hear(x) }
    }
    private func hear(_ x: [Float]) {
        guard let ear = ready() else { return }
        var y = x
        low.apply(&y); gain.apply(&y)
        lines += ear.hear(y)
        if show { let a = lines, b = ear.now(); DispatchQueue.main.async { self.onWords?(a, b) } }
    }
    private func ready() -> Ear? {
        if ear == nil, !noEar { ear = Ear(); noEar = ear == nil }
        return ear
    }

    /// The bell: closes the file, hears out the last words. `done` runs on the main thread.
    func close(_ done: @escaping (_ seconds: Double, _ levels: Data, _ lines: [Line]) -> Void) {
        sound.async {
            guard let s = self.spool else { return }
            self.push()
            s.close()
            self.spool = nil
            let t = s.seconds, l = s.levels
            self.listen.async {
                if let ear = self.ready(), t > 1 { self.lines += ear.finish(); ear.reset() }
                let w = self.lines
                self.lines = []
                DispatchQueue.main.async { done(t, l, w) }
            }
        }
    }
    /// Throw away what's being taped.
    func discard() { sound.async { self.spool?.close(); self.spool = nil; self.held = [] }; listen.async { self.lines = []; self.ear?.reset() } }

    /// Done for today: give the memory back.
    func rest() { listen.async { self.ear = nil; self.noEar = false } }

    /// Writes down a finished recording (one you added, or a tape left by a crash).
    func write(_ url: URL, raw: Bool, progress: @escaping (Double) -> Void) async -> (lines: [Line], levels: Data, seconds: Double) {
        await withCheckedContinuation { c in
            listen.async {
                var out: [Line] = [], lv = Data(), total = 0
                self.ear?.reset()
                let ear = self.ready()
                var g = Gain(), lo = LowCut(), sum: Float = 0, n = 0
                func eat(_ part: [Float]) {
                    for v in part { sum += v * v; n += 1; if n == Ear.rate { lv.append(Spool.byte(sum, n)); sum = 0; n = 0 } }
                    total += part.count
                    var y = part
                    lo.apply(&y); g.apply(&y)
                    if let ear { out += ear.hear(y) }
                }
                if raw, let h = try? FileHandle(forReadingFrom: url) {
                    let all = Double((try? h.seekToEnd()) ?? 1) / 2
                    try? h.seek(toOffset: 0)
                    while let d = try? h.read(upToCount: Ear.rate * 20), d.count > 1 {
                        eat(d.withUnsafeBytes { $0.bindMemory(to: Int16.self).map { Float($0) / 32768 } })
                        let p = Double(total) / max(1, all); DispatchQueue.main.async { progress(p) }
                    }
                    try? h.close()
                } else if let f = try? AVAudioFile(forReading: url), let fmt = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: Double(Ear.rate), channels: 1, interleaved: false), let conv = AVAudioConverter(from: f.processingFormat, to: fmt) {
                    let all = Double(f.length) / f.processingFormat.sampleRate
                    var end = false
                    while !end, let o = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: AVAudioFrameCount(Ear.rate * 10)) {
                        conv.convert(to: o, error: nil) { want, st in
                            guard let b = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: want), (try? f.read(into: b, frameCount: want)) != nil, b.frameLength > 0 else { st.pointee = .endOfStream; end = true; return nil }
                            st.pointee = .haveData; return b
                        }
                        guard o.frameLength > 0, let p = o.floatChannelData?[0] else { break }
                        eat(Array(UnsafeBufferPointer(start: p, count: Int(o.frameLength))))
                        let q = Double(total) / Double(Ear.rate) / max(1, all); DispatchQueue.main.async { progress(q) }
                    }
                }
                if let ear { out += ear.finish(); ear.reset() }
                c.resume(returning: (out, lv, Double(total) / Double(Ear.rate)))
            }
        }
    }
}
