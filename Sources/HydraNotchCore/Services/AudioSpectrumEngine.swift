import Accelerate
import Combine
import Darwin
import Foundation

// Lock-free single-producer/single-consumer sample snapshot buffer safe for the CoreAudio real-time thread
public final class RealtimeSpectrumBuffer: @unchecked Sendable {
    public static let frameCapacity = 512

    private let samplesPtr: UnsafeMutablePointer<Float>
    private let stagingPtr: UnsafeMutablePointer<Float>
    private let statePtr: UnsafeMutablePointer<Int32> // 0 = empty, 1 = reading, 2 = ready
    private var writeIndex: Int = 0
    private var sampleRateValue: Double = 48_000

    public init() {
        samplesPtr = UnsafeMutablePointer<Float>.allocate(capacity: Self.frameCapacity)
        stagingPtr = UnsafeMutablePointer<Float>.allocate(capacity: Self.frameCapacity)
        statePtr = UnsafeMutablePointer<Int32>.allocate(capacity: 1)
        samplesPtr.initialize(repeating: 0, count: Self.frameCapacity)
        stagingPtr.initialize(repeating: 0, count: Self.frameCapacity)
        statePtr.initialize(to: 0)
    }

    deinit {
        samplesPtr.deinitialize(count: Self.frameCapacity)
        samplesPtr.deallocate()
        stagingPtr.deinitialize(count: Self.frameCapacity)
        stagingPtr.deallocate()
        statePtr.deinitialize(count: 1)
        statePtr.deallocate()
    }

    @inline(__always)
    public func pushInterleaved(_ src: UnsafePointer<Float>, frames: Int, channels: Int, gain: Float = 1.0) {
        let ch = max(1, channels)
        let cap = Self.frameCapacity
        for f in 0..<frames {
            var mono: Float = 0
            let base = f * ch
            for c in 0..<ch {
                mono += src[base + c]
            }
            stagingPtr[writeIndex] = (mono / Float(ch)) * gain
            writeIndex += 1
            if writeIndex >= cap {
                writeIndex = 0
                publishStagingIfFree()
            }
        }
    }

    @inline(__always)
    public func pushPlanar(left: UnsafePointer<Float>, right: UnsafePointer<Float>?, frames: Int, gain: Float = 1.0) {
        let cap = Self.frameCapacity
        for f in 0..<frames {
            let mono: Float
            if let r = right {
                mono = (left[f] + r[f]) * 0.5 * gain
            } else {
                mono = left[f] * gain
            }
            stagingPtr[writeIndex] = mono
            writeIndex += 1
            if writeIndex >= cap {
                writeIndex = 0
                publishStagingIfFree()
            }
        }
    }

    @inline(__always)
    private func publishStagingIfFree() {
        // Only publish if consumer is not currently reading (state == 0 or 2)
        if statePtr.pointee != 1 {
            memcpy(samplesPtr, stagingPtr, Self.frameCapacity * MemoryLayout<Float>.size)
            OSMemoryBarrier()
            statePtr.pointee = 2
        }
    }

    public func consume(into destination: inout [Float]) -> Bool {
        guard statePtr.pointee == 2 else { return false }
        statePtr.pointee = 1
        OSMemoryBarrier()
        if destination.count != Self.frameCapacity {
            destination = [Float](repeating: 0, count: Self.frameCapacity)
        }
        destination.withUnsafeMutableBufferPointer { dst in
            if let base = dst.baseAddress {
                memcpy(base, samplesPtr, Self.frameCapacity * MemoryLayout<Float>.size)
            }
        }
        OSMemoryBarrier()
        statePtr.pointee = 0
        return true
    }

    public func setSampleRate(_ sr: Double) {
        if sr > 8000 {
            sampleRateValue = sr
        }
    }

    public var sampleRate: Double { sampleRateValue }
}

// Lightweight pre-allocated 5-band FFT spectrum analyzer with adaptive AGC and asymmetric attack/decay smoothing
public final class AudioSpectrumAnalyzer {
    public let bandCount = 5
    private let fftSize = RealtimeSpectrumBuffer.frameCapacity
    private let log2n: vDSP_Length
    private let fftSetup: FFTSetup?
    private var window: [Float]
    private var realBuf: [Float]
    private var imagBuf: [Float]
    private var magnitudes: [Float]
    private var smoothedBands: [Double]
    private var adaptivePeak: Double = 0.12

    public init() {
        self.log2n = vDSP_Length(round(log2(Double(RealtimeSpectrumBuffer.frameCapacity))))
        self.fftSetup = vDSP_create_fftsetup(log2n, FFTRadix(kFFTRadix2))
        self.window = [Float](repeating: 0, count: RealtimeSpectrumBuffer.frameCapacity)
        vDSP_hann_window(&self.window, vDSP_Length(RealtimeSpectrumBuffer.frameCapacity), Int32(vDSP_HANN_NORM))
        self.realBuf = [Float](repeating: 0, count: RealtimeSpectrumBuffer.frameCapacity / 2)
        self.imagBuf = [Float](repeating: 0, count: RealtimeSpectrumBuffer.frameCapacity / 2)
        self.magnitudes = [Float](repeating: 0, count: RealtimeSpectrumBuffer.frameCapacity / 2)
        self.smoothedBands = [Double](repeating: 0.18, count: 5)
    }

    deinit {
        if let setup = fftSetup {
            vDSP_destroy_fftsetup(setup)
        }
    }

    public func reset() {
        smoothedBands = [Double](repeating: 0.18, count: bandCount)
        adaptivePeak = 0.12
    }

    public func decayStep() -> [CGFloat] {
        for i in 0..<bandCount {
            smoothedBands[i] = max(0.18, smoothedBands[i] * 0.78)
        }
        return smoothedBands.map { CGFloat($0) }
    }

    public func analyze(samples: [Float], sampleRate: Double = 48_000) -> [CGFloat] {
        guard samples.count == fftSize, let setup = fftSetup else {
            return smoothedBands.map { CGFloat($0) }
        }

        var windowed = [Float](repeating: 0, count: fftSize)
        vDSP_vmul(samples, 1, window, 1, &windowed, 1, vDSP_Length(fftSize))

        let halfN = fftSize / 2
        realBuf.withUnsafeMutableBufferPointer { rPtr in
            imagBuf.withUnsafeMutableBufferPointer { iPtr in
                var split = DSPSplitComplex(realp: rPtr.baseAddress!, imagp: iPtr.baseAddress!)
                windowed.withUnsafeBytes { raw in
                    let complexPtr = raw.bindMemory(to: DSPComplex.self)
                    vDSP_ctoz(complexPtr.baseAddress!, 2, &split, 1, vDSP_Length(halfN))
                }
                vDSP_fft_zrip(setup, &split, 1, log2n, FFTDirection(FFT_FORWARD))
                vDSP_zvabs(&split, 1, &magnitudes, 1, vDSP_Length(halfN))
            }
        }

        let binHz = max(1.0, sampleRate / Double(fftSize))
        // 5 perceptual frequency bands (sub-bass/bass -> low-mid -> mid -> high-mid -> treble)
        let ranges: [(Double, Double)] = [
            (40, 180),
            (180, 520),
            (520, 1400),
            (1400, 3800),
            (3800, 11000)
        ]

        var rawEnergies = [Double](repeating: 0, count: bandCount)
        var frameMax = 0.0
        for (idx, (lowHz, highHz)) in ranges.enumerated() {
            let startBin = max(1, min(halfN - 1, Int(floor(lowHz / binHz))))
            let endBin = max(startBin, min(halfN - 1, Int(ceil(highHz / binHz))))
            var sum: Double = 0
            for b in startBin...endBin {
                sum += Double(magnitudes[b])
            }
            let avg = sum / Double(max(1, endBin - startBin + 1))
            // Apply mild perceptual tilt so highs remain visible alongside bass
            let weighted = avg * (1.0 + Double(idx) * 0.22)
            let compressed = log1p(weighted * 0.45)
            rawEnergies[idx] = compressed
            if compressed > frameMax { frameMax = compressed }
        }

        // Adaptive AGC: tracks loudest recent frame, slowly relaxes so quiet tracks stay expressive
        if frameMax > adaptivePeak {
            adaptivePeak = adaptivePeak * 0.65 + frameMax * 0.35
        } else {
            adaptivePeak = max(0.08, adaptivePeak * 0.985)
        }

        for i in 0..<bandCount {
            let norm = min(1.0, max(0.0, rawEnergies[i] / max(0.08, adaptivePeak)))
            let target = 0.18 + norm * 0.82
            let coeff = target > smoothedBands[i] ? 0.65 : 0.24
            smoothedBands[i] = smoothedBands[i] + (target - smoothedBands[i]) * coeff
        }

        return smoothedBands.map { CGFloat(min(1.0, max(0.18, $0))) }
    }
}

// Isolated ObservableObject so 20 Hz equalizer updates ONLY re-render LiveEqualizerBarsView, never AppState/NotchRootView
@MainActor
public final class AudioSpectrumStore: ObservableObject {
    @Published public var levels: [CGFloat] = [0.22, 0.22, 0.22, 0.22, 0.22]
    @Published public var isLiveActive: Bool = false

    private let buffer: RealtimeSpectrumBuffer
    private let analyzer = AudioSpectrumAnalyzer()
    private var sampleScratch = [Float](repeating: 0, count: RealtimeSpectrumBuffer.frameCapacity)
    private var pollTimer: Timer?
    private var silentFrames = 0

    public init(buffer: RealtimeSpectrumBuffer) {
        self.buffer = buffer
    }

    public func setActive(_ active: Bool) {
        if active {
            isLiveActive = true
            silentFrames = 0
            if pollTimer == nil {
                let t = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
                    Task { @MainActor in
                        self?.step()
                    }
                }
                t.tolerance = 0.015
                pollTimer = t
            }
        } else {
            isLiveActive = false
            pollTimer?.invalidate()
            pollTimer = nil
            analyzer.reset()
            levels = [0.22, 0.22, 0.22, 0.22, 0.22]
        }
    }

    private func step() {
        if buffer.consume(into: &sampleScratch) {
            silentFrames = 0
            levels = analyzer.analyze(samples: sampleScratch, sampleRate: buffer.sampleRate)
        } else {
            silentFrames += 1
            if silentFrames <= 15 {
                levels = analyzer.decayStep()
            }
        }
    }
}
