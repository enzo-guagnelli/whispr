import AVFoundation

/// Convertit le son reçu en mono 16 kHz, le format attendu par les modèles.
final class Resampler {
    private static let output = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: false)!
    private let input: AVAudioFormat
    private let converter: AVAudioConverter

    init?(from input: AVAudioFormat) {
        guard input.sampleRate > 0, input.channelCount > 0,
              let converter = AVAudioConverter(from: input, to: Self.output) else { return nil }
        self.input = input
        self.converter = converter
    }

    func convert(_ buffer: AVAudioPCMBuffer) -> [Float] {
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * 16_000 / input.sampleRate) + 32
        guard let converted = AVAudioPCMBuffer(pcmFormat: Self.output, frameCapacity: capacity) else { return [] }
        var given = false
        converter.convert(to: converted, error: nil) { _, status in
            status.pointee = given ? .noDataNow : .haveData
            defer { given = true }
            return given ? nil : buffer
        }
        guard let data = converted.floatChannelData?[0] else { return [] }
        return Array(UnsafeBufferPointer(start: data, count: Int(converted.frameLength)))
    }
}

enum Voice {
    /// Évite que le modèle invente une phrase à partir d'un silence.
    static func isPresent(in samples: [Float]) -> Bool {
        let frame = 1_600
        guard samples.count >= 2 * frame else { return false }
        return stride(from: 0, to: samples.count - frame, by: frame).contains { level(samples[$0..<$0 + frame]) > 0.003 }
    }

    static func level(_ samples: ArraySlice<Float>) -> Float {
        (samples.reduce(Float(0)) { $0 + $1 * $1 } / Float(max(1, samples.count))).squareRoot()
    }
}
