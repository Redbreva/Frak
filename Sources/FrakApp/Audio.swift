import AVFoundation
import Foundation
import FrakCore

private let kSampleRate: Double = 48_000
private let kNoiseTableSize = 32_768

private func makeNoiseTable() -> [Float] {
    var lfsr: UInt32 = 0x1FFFF
    var table = [Float](repeating: 0, count: kNoiseTableSize)
    for i in 0..<kNoiseTableSize {
        let bit = ((lfsr >> 0) ^ (lfsr >> 5)) & 1
        lfsr = (lfsr >> 1) | (bit << 16)
        if lfsr == 0 { lfsr = 0x1FFFF }
        table[i] = (lfsr & 1) == 0 ? 1 : -1
    }
    return table
}
private let gNoise = makeNoiseTable()

private func polyBLEP(_ t: Float, _ dt: Float) -> Float {
    if t < dt { let x = t / dt; return x + x - x * x - 1 }
    if t > 1 - dt { let x = (t - 1) / dt; return x * x + x + x + 1 }
    return 0
}

private func panGains(_ pan: Float) -> (Float, Float) {
    let a = (max(-1, min(1, pan)) + 1) * .pi * 0.25
    return (cosf(a), sinf(a))
}

enum Song {
    struct Note { var beat: Double; var midi: Double; var len: Double }
    // Authentic 1984 BBC Micro Frak! Hornpipe / Trumpet Voluntary melody extracted from $.Frak!
    static let title: (tempo: Double, notes: [Note]) = (
        180,
        [
            Note(beat: 0.0, midi: 53, len: 0.9), Note(beat: 1.0, midi: 53, len: 0.9),
            Note(beat: 2.0, midi: 53, len: 0.9), Note(beat: 3.0, midi: 53, len: 2.7),
            Note(beat: 6.0, midi: 53, len: 0.9), Note(beat: 7.0, midi: 53, len: 0.9),
            Note(beat: 8.0, midi: 53, len: 0.9), Note(beat: 9.0, midi: 53, len: 1.8),
            Note(beat: 11.0, midi: 72, len: 0.9), Note(beat: 12.0, midi: 69, len: 1.8),
            Note(beat: 14.0, midi: 65, len: 0.9), Note(beat: 15.0, midi: 69, len: 1.8),
            Note(beat: 17.0, midi: 72, len: 0.9), Note(beat: 18.0, midi: 77, len: 1.8),
            Note(beat: 20.0, midi: 72, len: 0.9), Note(beat: 21.0, midi: 69, len: 1.8),
            Note(beat: 23.0, midi: 65, len: 0.9),
            Note(beat: 24.0, midi: 60, len: 0.9), Note(beat: 25.0, midi: 60, len: 0.9),
            Note(beat: 26.0, midi: 60, len: 0.9), Note(beat: 27.0, midi: 60, len: 2.7),
            Note(beat: 30.0, midi: 67, len: 0.9), Note(beat: 31.0, midi: 64, len: 1.8),
            Note(beat: 33.0, midi: 60, len: 0.9), Note(beat: 34.0, midi: 64, len: 1.8),
            Note(beat: 36.0, midi: 67, len: 0.9), Note(beat: 37.0, midi: 70, len: 1.8),
            Note(beat: 39.0, midi: 67, len: 0.9), Note(beat: 40.0, midi: 64, len: 1.8),
            Note(beat: 42.0, midi: 60, len: 1.8)
        ]
    )
    static let levelClear: (tempo: Double, notes: [Note]) = (
        168,
        [
            Note(beat: 0.0, midi: 60, len: 0.35), Note(beat: 0.4, midi: 64, len: 0.35),
            Note(beat: 0.8, midi: 67, len: 0.35), Note(beat: 1.2, midi: 72, len: 0.55),
            Note(beat: 1.9, midi: 76, len: 0.90)
        ]
    )
    static let gameOver: (tempo: Double, notes: [Note]) = (
        92,
        [
            Note(beat: 0.0, midi: 64, len: 0.65), Note(beat: 0.75, midi: 62, len: 0.65),
            Note(beat: 1.5, midi: 60, len: 0.65), Note(beat: 2.25, midi: 57, len: 1.5)
        ]
    )
}

private enum WaveShape { case square(duty: Float), triangle, noise }

private struct Voice {
    var active = false
    var wave: WaveShape = .square(duty: 0.5)
    var freq: Double = 440
    var freqEnd: Double = 440
    var freqSlide: Double = 0
    var dur: Double = 0.1
    var t: Double = 0
    var amp: Float = 0.2
    var attack: Float = 0.005
    var decay: Float = 0.1
    var pan: Float = 0
    var phase: Double = 0
    var noisePos: Float = 0
    var noiseRate: Float = 0.2
    var lpf: Float = 1.0
    var lpfState: Float = 0

    mutating func step(dt: Double) -> (Float, Float) {
        t += dt
        if t >= dur { active = false; return (0, 0) }
        if freqSlide != 0 {
            freq = max(35, min(6000, freq + (freqEnd - freq) * min(1, dt * freqSlide)))
        }
        let env: Float
        if t < Double(attack) {
            env = Float(t) / max(0.0005, attack)
        } else {
            let rem = max(0, 1.0 - Float(t - Double(attack)) / max(0.01, Float(dur) - attack))
            env = powf(rem, max(0.5, decay * 6))
        }

        let s: Float
        switch wave {
        case let .square(duty):
            let pInc = freq * dt
            phase += pInc
            if phase >= 1 { phase -= floor(phase) }
            let raw: Float = Float(phase) < duty ? 1 : -1
            let corr = polyBLEP(Float(phase), Float(pInc)) - polyBLEP(fmodf(Float(phase) + (1 - duty), 1), Float(pInc))
            s = raw + corr
        case .triangle:
            phase += freq * dt
            if phase >= 1 { phase -= floor(phase) }
            s = 4.0 * abs(Float(phase) - 0.5) - 1.0
        case .noise:
            noisePos += noiseRate
            let idx = Int(noisePos) % kNoiseTableSize
            lpfState += (gNoise[idx] - lpfState) * lpf
            s = lpfState
        }

        let out = s * amp * env
        let (gl, gr) = panGains(pan)
        return (out * gl, out * gr)
    }
}

/// Real-time 48 kHz polyBLEP + 17-bit LFSR chip synth & hall reverb for Frak!.
final class AudioEngine {
    private let engine = AVAudioEngine()
    private let reverb = AVAudioUnitReverb()
    private var sourceNode: AVAudioSourceNode?
    private let lock = NSLock()
    private var voices: [Voice] = Array(repeating: Voice(), count: 24)
    private var songNotes: [Song.Note] = []
    private var songTempo: Double = 120
    private var songLoop = false
    private var songLoopLen: Double = 4
    private var songBeat: Double = 0
    private var songPlaying = false

    var masterMuted = false

    func start() {
        let fmt = AVAudioFormat(standardFormatWithSampleRate: kSampleRate, channels: 2)!
        let node = AVAudioSourceNode(format: fmt) { [weak self] _, _, frameCount, audioData -> OSStatus in
            guard let self else { return noErr }
            let abl = UnsafeMutableAudioBufferListPointer(audioData)
            let L = abl[0].mData!.assumingMemoryBound(to: Float.self)
            let R = abl.count > 1 ? abl[1].mData!.assumingMemoryBound(to: Float.self) : L
            self.renderFrames(Int(frameCount), left: L, right: R)
            return noErr
        }
        sourceNode = node
        reverb.loadFactoryPreset(.smallRoom)
        reverb.wetDryMix = 16
        engine.attach(node)
        engine.attach(reverb)
        engine.connect(node, to: reverb, format: fmt)
        engine.connect(reverb, to: engine.mainMixerNode, format: fmt)
        try? engine.start()
    }

    func stop() { engine.stop() }

    private func renderFrames(_ frames: Int, left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>) {
        lock.lock()
        defer { lock.unlock() }
        if masterMuted {
            for i in 0..<frames { left[i] = 0; right[i] = 0 }
            return
        }
        let dt = 1.0 / kSampleRate
        for i in 0..<frames {
            if songPlaying { advanceSong(dt: dt) }
            var l: Float = 0, r: Float = 0
            for v in voices.indices where voices[v].active {
                let (vl, vr) = voices[v].step(dt: dt)
                l += vl; r += vr
            }
            left[i] = tanhf(l * 0.9)
            right[i] = tanhf(r * 0.9)
        }
    }

    private func advanceSong(dt: Double) {
        let prev = songBeat
        songBeat += dt * (songTempo / 60.0)
        for n in songNotes where n.beat >= prev && n.beat < songBeat {
            let hz = 440.0 * pow(2.0, (n.midi - 69.0) / 12.0)
            let sec = n.len * (60.0 / songTempo)
            emitUnlocked(Voice(active: true, wave: .square(duty: 0.25), freq: hz, freqEnd: hz, dur: sec, amp: 0.14, attack: 0.008, decay: 0.12))
        }
        if songBeat >= songLoopLen {
            if songLoop { songBeat = 0 } else { songPlaying = false }
        }
    }

    private func emitUnlocked(_ v: Voice) {
        if let idx = voices.firstIndex(where: { !$0.active }) {
            voices[idx] = v
        } else {
            voices[0] = v
        }
    }

    private func emit(_ v: Voice) {
        lock.lock()
        emitUnlocked(v)
        lock.unlock()
    }

    func startSong(_ song: (tempo: Double, notes: [Song.Note]), loop: Bool) {
        lock.lock()
        songNotes = song.notes
        songTempo = song.tempo
        songLoop = loop
        songLoopLen = (song.notes.last.map { $0.beat + $0.len } ?? 4) + 0.5
        songBeat = 0
        songPlaying = true
        lock.unlock()
    }

    func stopSong() {
        lock.lock(); songPlaying = false; lock.unlock()
    }

    func menuMove() {
        emit(Voice(active: true, wave: .square(duty: 0.5), freq: 640, freqEnd: 820, freqSlide: 18, dur: 0.05, amp: 0.12))
    }

    func menuSelect() {
        emit(Voice(active: true, wave: .square(duty: 0.5), freq: 520, freqEnd: 1040, freqSlide: 16, dur: 0.11, amp: 0.18))
    }

    func play(_ event: SoundEvent) {
        switch event {
        case .yoYoThrow:
            emit(Voice(active: true, wave: .square(duty: 0.25), freq: 380, freqEnd: 920, freqSlide: 14, dur: 0.14, amp: 0.16))
        case let .yoYoHit(pts):
            let f = 480.0 + Double(pts) * 0.8
            emit(Voice(active: true, wave: .square(duty: 0.5), freq: f, freqEnd: f * 1.45, freqSlide: 12, dur: 0.12, amp: 0.22))
            emit(Voice(active: true, wave: .noise, dur: 0.10, amp: 0.18, noiseRate: 0.32, lpf: 0.5))
        case .jump:
            emit(Voice(active: true, wave: .triangle, freq: 240, freqEnd: 560, freqSlide: 15, dur: 0.14, amp: 0.24))
        case .footstep:
            emit(Voice(active: true, wave: .noise, dur: 0.035, amp: 0.08, noiseRate: 0.16, lpf: 0.22))
        case .keyPickup:
            emit(Voice(active: true, wave: .square(duty: 0.5), freq: 660, freqEnd: 1320, freqSlide: 10, dur: 0.28, amp: 0.22))
            emit(Voice(active: true, wave: .triangle, freq: 990, freqEnd: 1480, freqSlide: 8, dur: 0.24, amp: 0.16))
        case .bulbPickup:
            emit(Voice(active: true, wave: .triangle, freq: 440, freqEnd: 1120, freqSlide: 9, dur: 0.26, amp: 0.22))
        case .gemPickup:
            emit(Voice(active: true, wave: .square(duty: 0.25), freq: 880, freqEnd: 1320, freqSlide: 14, dur: 0.15, amp: 0.17))
        case .lightsOut:
            emit(Voice(active: true, wave: .square(duty: 0.5), freq: 420, freqEnd: 75, freqSlide: 4.5, dur: 0.65, amp: 0.26))
        case .frakDeath:
            // Comical slide-whistle drop + crunchy cavern "FRAK!" exclamation
            emit(Voice(active: true, wave: .square(duty: 0.25), freq: 720, freqEnd: 110, freqSlide: 5.5, dur: 0.55, amp: 0.25))
            emit(Voice(active: true, wave: .noise, dur: 0.35, amp: 0.26, noiseRate: 0.22, lpf: 0.35))
        case .levelStart:
            emit(Voice(active: true, wave: .square(duty: 0.5), freq: 330, freqEnd: 660, freqSlide: 8, dur: 0.25, amp: 0.20))
        case .levelClear:
            startSong(Song.levelClear, loop: false)
        case .extraLife:
            emit(Voice(active: true, wave: .square(duty: 0.5), freq: 587, freqEnd: 1175, freqSlide: 7, dur: 0.38, amp: 0.24))
        }
    }
}
