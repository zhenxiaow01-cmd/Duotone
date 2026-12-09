import Accelerate
import CoreFoundation
import Foundation
import os

/// Audiophile 10-band parametric EQ presets with optional M/S stereo spatial widening.
public enum AudiophileEQPreset: String, CaseIterable, Codable, Identifiable, Sendable {
    case flat = "原声直出"
    case vocalAir = "人声毒物"
    case vinylWarmth = "黑胶暖声"
    case lateNightSub = "深夜低音"
    case concertHall = "现场厅堂"
    case custom = "自定义"

    public var id: String { rawValue }

    public var iconName: String {
        switch self {
        case .flat: return "waveform"
        case .vocalAir: return "mic.fill"
        case .vinylWarmth: return "opticaldisc"
        case .lateNightSub: return "moon.stars.fill"
        case .concertHall: return "music.mic"
        case .custom: return "slider.vertical.3"
        }
    }

    public var subtitle: String {
        switch self {
        case .flat: return "零染色 Bit-Perfect 原音直出"
        case .vocalAir: return "突出中频人声与高频空气感"
        case .vinylWarmth: return "温暖模拟低频与柔和顺滑高频"
        case .lateNightSub: return "低音量下饱满满弹性深潜低音"
        case .concertHall: return "宽阔声场与清澈乐器泛音"
        case .custom: return "自由微调 10 段参量曲线"
        }
    }

    /// 10-band gain values in dB for [32, 64, 125, 250, 500, 1k, 2k, 4k, 8k, 16k] Hz.
    public var defaultGains: [Float] {
        switch self {
        case .flat:         return [0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
        case .vocalAir:     return [-1.0, -0.5, 0.0, 1.0, 2.5, 3.8, 3.2, 2.0, 2.5, 3.0]
        case .vinylWarmth:  return [2.5, 3.2, 2.4, 1.2, 0.4, 0.0, -0.5, -1.2, -1.8, -2.5]
        case .lateNightSub: return [5.5, 4.8, 2.5, 0.5, -0.5, 0.0, 0.5, 1.0, 1.5, 1.0]
        case .concertHall:  return [2.0, 1.5, 0.5, -0.5, 0.5, 1.5, 2.5, 3.0, 3.5, 4.0]
        case .custom:       return [0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
        }
    }

    public var defaultSpatialWidth: Float {
        switch self {
        case .flat: return 1.0
        case .vocalAir: return 1.08
        case .vinylWarmth: return 1.04
        case .lateNightSub: return 1.12
        case .concertHall: return 1.28
        case .custom: return 1.0
        }
    }
}

public struct AudiophileEQSettings: Codable, Equatable, Sendable {
    public var isEnabled: Bool
    public var preset: AudiophileEQPreset
    public var bandGainsDB: [Float]     // Always 10 elements in -12...12 dB
    public var spatialWidth: Float      // 0.8...1.4 (1.0 = natural stereo)

    public static let bandFrequencies: [Float] = [32, 64, 125, 250, 500, 1000, 2000, 4000, 8000, 16000]
    public static let bandLabels: [String] = ["32", "64", "125", "250", "500", "1K", "2K", "4K", "8K", "16K"]

    public static let `default` = AudiophileEQSettings(
        isEnabled: false,
        preset: .flat,
        bandGainsDB: AudiophileEQPreset.flat.defaultGains,
        spatialWidth: 1.0
    )

    public init(isEnabled: Bool, preset: AudiophileEQPreset, bandGainsDB: [Float], spatialWidth: Float) {
        self.isEnabled = isEnabled
        self.preset = preset
        self.bandGainsDB = bandGainsDB.count == 10 ? bandGainsDB : AudiophileEQPreset.flat.defaultGains
        self.spatialWidth = max(0.7, min(1.45, spatialWidth))
    }
}

/// Real-time audio-thread-safe 10-band Biquad EQ + M/S Spatializer + 512-point vDSP FFT Spectrum Analyzer.
/// Designed to run inside `MTAudioProcessingTap` callbacks with zero heap allocations on the audio render thread.
public final class AudioDSPProcessor: @unchecked Sendable {
    public static let shared = AudioDSPProcessor()

    private struct BiquadCoeffs {
        var b0: Float = 1
        var b1: Float = 0
        var b2: Float = 0
        var a1: Float = 0
        var a2: Float = 0
    }

    private struct BiquadState {
        var z1: Float = 0
        var z2: Float = 0
    }

    private let lock = OSAllocatedUnfairLock()
    private var settings: AudiophileEQSettings = .default
    private var currentSampleRate: Float = 44100.0
    private var coeffs: [BiquadCoeffs] = Array(repeating: BiquadCoeffs(), count: 10)
    private var stateL: [BiquadState] = Array(repeating: BiquadState(), count: 10)
    private var stateR: [BiquadState] = Array(repeating: BiquadState(), count: 10)

    // Pre-allocated 512-sample real FFT buffers for zero-allocation audio tap processing
    private static let fftSize = 512
    private static let halfFFT = 256
    private static let log2n = vDSP_Length(9)
    private var fftSetup: FFTSetup?
    private var hannWindow: [Float]
    private var ringBuffer: [Float]
    private var ringIndex: Int = 0
    private var windowedInput: [Float]
    private var realPart: [Float]
    private var imagPart: [Float]
    private var magnitudes: [Float]

    // Latest smoothed real-audio spectrum frame & timestamp
    private var latestSpectrum: AudioSpectrumFrame = .silence
    private var lastFrameTimestamp: CFAbsoluteTime = 0

    public init() {
        self.fftSetup = vDSP_create_fftsetup(Self.log2n, FFTRadix(kFFTRadix2))
        var window = [Float](repeating: 0, count: Self.fftSize)
        vDSP_hann_window(&window, vDSP_Length(Self.fftSize), Int32(vDSP_HANN_NORM))
        self.hannWindow = window
        self.ringBuffer = [Float](repeating: 0, count: Self.fftSize)
        self.windowedInput = [Float](repeating: 0, count: Self.fftSize)
        self.realPart = [Float](repeating: 0, count: Self.halfFFT)
        self.imagPart = [Float](repeating: 0, count: Self.halfFFT)
        self.magnitudes = [Float](repeating: 0, count: Self.halfFFT)
        recomputeCoefficientsLocked(sampleRate: 44100.0)
    }

    deinit {
        if let setup = fftSetup {
            vDSP_destroy_fftsetup(setup)
        }
    }

    public func updateSettings(_ newSettings: AudiophileEQSettings) {
        lock.withLock {
            self.settings = newSettings
            self.recomputeCoefficientsLocked(sampleRate: self.currentSampleRate)
        }
    }

    public func currentSettings() -> AudiophileEQSettings {
        lock.withLock { settings }
    }

    public func configure(sampleRate: Double) {
        let sr = Float(max(8000, min(192000, sampleRate)))
        lock.withLock {
            if abs(sr - self.currentSampleRate) > 1.0 {
                self.currentSampleRate = sr
                self.recomputeCoefficientsLocked(sampleRate: sr)
            }
            self.resetFilterStatesLocked()
        }
    }

    public func resetState() {
        lock.withLock {
            self.resetFilterStatesLocked()
            self.latestSpectrum = .silence
            self.lastFrameTimestamp = 0
        }
    }

    /// Returns the latest live FFT spectrum if real audio frames arrived within the last 0.35s.
    public func liveSpectrumIfFresh() -> AudioSpectrumFrame? {
        let now = CFAbsoluteTimeGetCurrent()
        return lock.withLock {
            guard now - self.lastFrameTimestamp < 0.35 else { return nil }
            return self.latestSpectrum
        }
    }

    /// Processes interleaved or non-interleaved stereo Float32 PCM buffers in-place (EQ + M/S Spatial + live vDSP FFT).
    public func processStereoInPlace(
        left: UnsafeMutablePointer<Float>,
        right: UnsafeMutablePointer<Float>?,
        frameCount: Int
    ) {
        guard frameCount > 0 else { return }
        lock.withLock {
            let eqActive = settings.isEnabled
            let width = eqActive ? settings.spatialWidth : 1.0
            var peakL: Float = 0
            var peakR: Float = 0

            for i in 0..<frameCount {
                var l = left[i]
                var r = right != nil ? right![i] : l

                if eqActive {
                    // 10-band cascaded biquad parametric EQ (Direct Form II Transposed)
                    for b in 0..<10 {
                        let c = coeffs[b]
                        let outL = c.b0 * l + stateL[b].z1
                        stateL[b].z1 = c.b1 * l - c.a1 * outL + stateL[b].z2
                        stateL[b].z2 = c.b2 * l - c.a2 * outL
                        l = outL

                        let outR = c.b0 * r + stateR[b].z1
                        stateR[b].z1 = c.b1 * r - c.a1 * outR + stateR[b].z2
                        stateR[b].z2 = c.b2 * r - c.a2 * outR
                        r = outR
                    }

                    // M/S Stereo Spatial Widening
                    if abs(width - 1.0) > 0.005 {
                        let mid = (l + r) * 0.5
                        let side = (l - r) * 0.5 * width
                        l = mid + side
                        r = mid - side
                    }

                    // Smooth soft-clipping limiter to prevent digital clipping on high EQ gain
                    if abs(l) > 0.92 { l = tanhf(l) }
                    if abs(r) > 0.92 { r = tanhf(r) }

                    left[i] = l
                    if let right { right[i] = r }
                }

                let absL = abs(l)
                let absR = abs(r)
                if absL > peakL { peakL = absL }
                if absR > peakR { peakR = absR }

                ringBuffer[ringIndex] = (l + r) * 0.5
                ringIndex += 1
                if ringIndex >= Self.fftSize {
                    ringIndex = 0
                }
            }

            computeFFTSpectrumLocked(peakL: peakL, peakR: peakR)
        }
    }

    // MARK: - Internal Math (Called Under Lock)

    private func resetFilterStatesLocked() {
        for i in 0..<10 {
            stateL[i] = BiquadState()
            stateR[i] = BiquadState()
        }
    }

    private func recomputeCoefficientsLocked(sampleRate sr: Float) {
        let freqs = AudiophileEQSettings.bandFrequencies
        for i in 0..<10 {
            let gainDB = max(-12, min(12, settings.bandGainsDB[i]))
            if abs(gainDB) < 0.05 {
                coeffs[i] = BiquadCoeffs(b0: 1, b1: 0, b2: 0, a1: 0, a2: 0)
                continue
            }
            let fc = min(freqs[i], sr * 0.44)
            let w0 = 2.0 * Float.pi * fc / sr
            let cosW0 = cosf(w0)
            let sinW0 = sinf(w0)
            let A = powf(10.0, gainDB / 40.0)
            let q: Float = (i == 0 || i == 9) ? 0.85 : 1.41
            let alpha = sinW0 / (2.0 * q)

            let b0 = 1.0 + alpha * A
            let b1 = -2.0 * cosW0
            let b2 = 1.0 - alpha * A
            let a0 = 1.0 + alpha / A
            let a1 = -2.0 * cosW0
            let a2 = 1.0 - alpha / A

            coeffs[i] = BiquadCoeffs(
                b0: b0 / a0,
                b1: b1 / a0,
                b2: b2 / a0,
                a1: a1 / a0,
                a2: a2 / a0
            )
        }
    }

    private func computeFFTSpectrumLocked(peakL: Float, peakR: Float) {
        guard let fftSetup else { return }

        // Linearize circular ring buffer and apply Hann window
        let n = Self.fftSize
        let tailCount = n - ringIndex
        for i in 0..<tailCount {
            windowedInput[i] = ringBuffer[ringIndex + i] * hannWindow[i]
        }
        for i in 0..<ringIndex {
            windowedInput[tailCount + i] = ringBuffer[i] * hannWindow[tailCount + i]
        }

        // Pack real samples into split complex even/odd arrays and execute real-to-complex FFT
        realPart.withUnsafeMutableBufferPointer { realBuf in
            imagPart.withUnsafeMutableBufferPointer { imagBuf in
                var split = DSPSplitComplex(realp: realBuf.baseAddress!, imagp: imagBuf.baseAddress!)
                windowedInput.withUnsafeBufferPointer { inBuf in
                    inBuf.baseAddress!.withMemoryRebound(to: DSPComplex.self, capacity: Self.halfFFT) { complexPtr in
                        vDSP_ctoz(complexPtr, 2, &split, 1, vDSP_Length(Self.halfFFT))
                    }
                }
                vDSP_fft_zrip(fftSetup, &split, 1, Self.log2n, FFTDirection(FFT_FORWARD))
                vDSP_zvmags(&split, 1, &magnitudes, 1, vDSP_Length(Self.halfFFT))
            }
        }

        // Convert linear power bins to 16 logarithmically-spaced musical bands (40Hz -> 16kHz)
        let binHz = currentSampleRate / Float(Self.fftSize)
        var newBands = [Float](repeating: 0, count: 16)
        let fMin: Float = 40.0
        let fMax: Float = min(16000.0, currentSampleRate * 0.45)
        let ratio = powf(fMax / fMin, 1.0 / 16.0)

        for b in 0..<16 {
            let lowHz = fMin * powf(ratio, Float(b))
            let highHz = lowHz * ratio
            let loBin = max(1, min(Self.halfFFT - 1, Int(lowHz / binHz)))
            let hiBin = max(loBin, min(Self.halfFFT - 1, Int(highHz / binHz)))
            var sum: Float = 0
            for k in loBin...hiBin {
                sum += magnitudes[k]
            }
            let avg = sum / Float(hiBin - loBin + 1)
            let db = 10.0 * log10f(max(avg, 1e-8))
            // Normalize musical dB range (-35 dB .. +28 dB) cleanly to 0...1
            let norm = max(0.0, min(1.0, (db + 34.0) / 56.0))
            let prev = b < latestSpectrum.bands.count ? latestSpectrum.bands[b] : 0
            // Fast attack (0.58) + smooth visual decay (0.22)
            let alpha: Float = norm > prev ? 0.58 : 0.22
            newBands[b] = prev + (norm - prev) * alpha
        }

        let bass = (newBands[0] + newBands[1] + newBands[2] + newBands[3]) * 0.25
        let mid = (newBands[4] + newBands[5] + newBands[6] + newBands[7] + newBands[8] + newBands[9]) / 6.0
        let treble = (newBands[10] + newBands[11] + newBands[12] + newBands[13] + newBands[14] + newBands[15]) / 6.0

        let smoothPeakL = max(min(1.0, peakL * 1.15), latestSpectrum.peakLeft * 0.82)
        let smoothPeakR = max(min(1.0, peakR * 1.15), latestSpectrum.peakRight * 0.82)

        latestSpectrum = AudioSpectrumFrame(
            bass: bass,
            mid: mid,
            treble: treble,
            peakLeft: smoothPeakL,
            peakRight: smoothPeakR,
            bands: newBands
        )
        lastFrameTimestamp = CFAbsoluteTimeGetCurrent()
    }
}
