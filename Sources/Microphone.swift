import AVFoundation
import CoreAudio
import IOKit

/// Ouvre un micro directement par Core Audio, sans toucher au micro choisi dans les réglages du Mac.
/// Le micro du Mac répond tout de suite ; des AirPods mettent une à deux secondes à passer en mode micro.
final class Microphone {
    private struct Failure: LocalizedError {
        let status: OSStatus
        var errorDescription: String? { "Microphone error \(status)" }
    }

    private let device: AudioObjectID
    private let resampler: Resampler
    private let format: AVAudioFormat
    /// À part : Core Audio attend la fin des appels en cours quand on arrête le micro.
    private let queue = DispatchQueue(label: "whispr.micro.son", qos: .userInteractive)
    private var process: AudioDeviceIOProcID?

    private init(_ device: AudioObjectID) throws {
        var stream = AudioStreamBasicDescription()
        guard Self.read(device, kAudioDevicePropertyStreamFormat, kAudioObjectPropertyScopeInput, &stream),
              let format = AVAudioFormat(standardFormatWithSampleRate: stream.mSampleRate, channels: 1),
              let resampler = Resampler(from: format) else { throw Recorder.NoMicrophone() }
        self.device = device
        self.format = format
        self.resampler = resampler
    }

    /// Démarre le micro du Mac, ou celui des réglages s'il est préféré ou si le premier ne marche pas.
    static func start(preferMac: Bool, onAudio: @escaping ([Float]) -> Void) throws -> Microphone {
        if preferMac, !isLidClosed, let device = macMicrophone,
           let microphone = try? open(device, onAudio) { return microphone }
        guard let device = defaultMicrophone else { throw Recorder.NoMicrophone() }
        return try open(device, onAudio)
    }

    func stop() {
        guard let process else { return }
        AudioDeviceStop(device, process)
        AudioDeviceDestroyIOProcID(device, process)
        self.process = nil
    }

    private static func open(_ device: AudioObjectID, _ onAudio: @escaping ([Float]) -> Void) throws -> Microphone {
        let microphone = try Microphone(device)
        do { try microphone.run(onAudio) } catch {
            microphone.stop()
            throw error
        }
        return microphone
    }

    private func run(_ onAudio: @escaping ([Float]) -> Void) throws {
        let format = format, resampler = resampler
        try check(AudioDeviceCreateIOProcIDWithBlock(&process, device, queue) { _, input, _, _, _ in
            guard let buffer = Self.mono(input.pointee.mBuffers, format) else { return }
            let samples = resampler.convert(buffer)
            if !samples.isEmpty { onAudio(samples) }
        })
        try check(AudioDeviceStart(device, process))
    }

    private func check(_ status: OSStatus) throws {
        if status != noErr { throw Failure(status: status) }
    }

    /// La moyenne des deux premières voies : certains micros en ont plusieurs.
    private static func mono(_ source: AudioBuffer, _ format: AVAudioFormat) -> AVAudioPCMBuffer? {
        let channels = Int(source.mNumberChannels)
        guard channels > 0, let data = source.mData?.assumingMemoryBound(to: Float.self) else { return nil }
        let frames = Int(source.mDataByteSize) / MemoryLayout<Float>.size / channels
        guard frames > 0, let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames)),
              let output = buffer.floatChannelData?[0] else { return nil }
        buffer.frameLength = AVAudioFrameCount(frames)
        for i in 0..<frames {
            let first = data[i * channels]
            output[i] = channels == 1 ? first : (first + data[i * channels + 1]) / 2
        }
        return buffer
    }

    // MARK: Choix de l'appareil

    private static let system = AudioObjectID(kAudioObjectSystemObject)

    private static var defaultMicrophone: AudioObjectID? {
        var device = AudioObjectID(kAudioObjectUnknown)
        guard read(system, kAudioHardwarePropertyDefaultInputDevice, kAudioObjectPropertyScopeGlobal, &device),
              device != kAudioObjectUnknown else { return nil }
        return device
    }

    private static var macMicrophone: AudioObjectID? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyTranslateUIDToDevice,
            mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var uid = "BuiltInMicrophoneDevice" as CFString
        var device = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        let status = withUnsafePointer(to: &uid) {
            AudioObjectGetPropertyData(system, &address, UInt32(MemoryLayout<CFString>.size), $0, &size, &device)
        }
        return status == noErr && device != kAudioObjectUnknown ? device : nil
    }

    /// Capot fermé, le micro du Mac n'entend rien.
    private static var isLidClosed: Bool {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        guard service != 0 else { return false }
        defer { IOObjectRelease(service) }
        let state = IORegistryEntryCreateCFProperty(service, "AppleClamshellState" as CFString, kCFAllocatorDefault, 0)
        return state?.takeRetainedValue() as? Bool ?? false
    }

    private static func read<T>(
        _ object: AudioObjectID, _ selector: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope, _ value: inout T
    ) -> Bool {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
        var size = UInt32(MemoryLayout<T>.size)
        return AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr
    }
}
