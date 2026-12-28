import AVFoundation
import Accelerate

/// Enregistre le micro en mono 16 kHz et mesure les fréquences de la voix pour la barre.
final class Recorder: @unchecked Sendable {
    static let bandCount = 13
    var onLevels: @MainActor @Sendable ([Float]) -> Void = { _ in }

    private let queue = DispatchQueue(label: "whispr.micro", qos: .userInteractive)
    private let lock = NSLock()
    private var samples: [Float] = []
    private var engine: AVAudioEngine?
    private let spectrum = Spectrum()

    private struct NoMicrophone: LocalizedError {
        var errorDescription: String? { "Aucun micro disponible" }
    }

    func start(onError: @escaping @MainActor @Sendable (String) -> Void) {
        queue.async { [self] in
            stopEngine()
            lock.withLock { samples = [] }
            do { try startEngine() } catch {
                stopEngine()
                let message = error.localizedDescription
                Task { @MainActor in onError(message) }
            }
        }
    }

    /// Laisse 150 ms de plus au micro, pour ne pas couper la fin du dernier mot.
    func finish() async -> [Float] {
        await withCheckedContinuation { continuation in
            queue.asyncAfter(deadline: .now() + 0.15) { [self] in
                stopEngine()
                continuation.resume(returning: lock.withLock { samples })
            }
        }
    }

    func cancel() {
        queue.async { [self] in stopEngine() }
    }

    private func stopEngine() {
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil
    }

    private func startEngine() throws {
        // Un moteur neuf à chaque dictée suit le micro choisi dans les réglages du Mac.
        let engine = AVAudioEngine()
        let input = engine.inputNode.outputFormat(forBus: 0)
        let output = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: false)!
        guard input.sampleRate > 0, input.channelCount > 0,
              let converter = AVAudioConverter(from: input, to: output) else { throw NoMicrophone() }
        self.engine = engine

        engine.inputNode.installTap(onBus: 0, bufferSize: 1024, format: input) { [weak self] buffer, _ in
            guard let self else { return }
            let capacity = AVAudioFrameCount(Double(buffer.frameLength) * 16_000 / input.sampleRate) + 32
            guard let converted = AVAudioPCMBuffer(pcmFormat: output, frameCapacity: capacity) else { return }
            var given = false
            converter.convert(to: converted, error: nil) { _, status in
                status.pointee = given ? .noDataNow : .haveData
                defer { given = true }
                return given ? nil : buffer
            }
            guard let data = converted.floatChannelData?[0], converted.frameLength > 0 else { return }
            let recent = lock.withLock {
                self.samples.append(contentsOf: UnsafeBufferPointer(start: data, count: Int(converted.frameLength)))
                return Array(self.samples.suffix(Spectrum.size))
            }
            let levels = spectrum.levels(recent)
            let send = onLevels
            Task { @MainActor in send(levels) }
        }
        engine.prepare()
        try engine.start()
    }
}

/// Découpe la voix en bandes, du grave (à gauche) à l'aigu (à droite), avec des valeurs de 0 à 1.
final class Spectrum {
    static let size = 512
    private let fft = vDSP.FFT(log2n: 9, radix: .radix2, ofType: DSPSplitComplex.self)!
    private let window = vDSP.window(ofType: Float.self, usingSequence: .hanningDenormalized, count: 512, isHalfWindow: false)
    /// Limites des bandes, en cases de 31 Hz, entre environ 90 et 6 000 Hz.
    private let edges: [Int] = {
        var result = [3]
        for i in 1...Recorder.bandCount {
            let ideal = 3 * pow(64, Double(i) / Double(Recorder.bandCount))
            result.append(max(result[i - 1] + 1, Int(ideal.rounded())))
        }
        return result
    }()

    func levels(_ samples: [Float]) -> [Float] {
        guard samples.count == Self.size else { return Array(repeating: 0, count: Recorder.bandCount) }
        let windowed = vDSP.multiply(samples, window)
        let half = Self.size / 2
        var inReal = [Float](repeating: 0, count: half), inImag = inReal
        for i in 0..<half {
            inReal[i] = windowed[2 * i]
            inImag[i] = windowed[2 * i + 1]
        }
        var outReal = [Float](repeating: 0, count: half), outImag = outReal
        var power = [Float](repeating: 0, count: half)
        inReal.withUnsafeMutableBufferPointer { ir in
            inImag.withUnsafeMutableBufferPointer { ii in
                outReal.withUnsafeMutableBufferPointer { or in
                    outImag.withUnsafeMutableBufferPointer { oi in
                        let source = DSPSplitComplex(realp: ir.baseAddress!, imagp: ii.baseAddress!)
                        var result = DSPSplitComplex(realp: or.baseAddress!, imagp: oi.baseAddress!)
                        fft.forward(input: source, output: &result)
                        vDSP.squareMagnitudes(result, result: &power)
                    }
                }
            }
        }
        return (0..<Recorder.bandCount).map { band in
            let mean = vDSP.mean(power[edges[band]..<edges[band + 1]])
            let decibels = 10 * log10(mean / Float(half * half) + 1e-12)
            // Les aigus de la voix sont naturellement plus faibles : on les remonte un peu.
            return min(1, max(0, (decibels + 62 + Float(band) * 1.5) / 45))
        }
    }
}
