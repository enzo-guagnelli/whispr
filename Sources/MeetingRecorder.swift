import AVFoundation
import CoreAudio

/// Enregistre une réunion : le micro, et le son du Mac pour entendre les autres participants.
/// Rend le son par morceaux d'une demi-minute au plus, coupés dans un silence.
final class MeetingRecorder: @unchecked Sendable {
    struct Chunk: Sendable {
        let start: TimeInterval
        let samples: [Float]
    }

    static let rate = 16_000
    private static let longest = 28 * rate
    /// Le temps que les derniers sons arrivent, avant de mélanger les deux sources.
    private static let delay = rate / 2

    let chunks: AsyncStream<Chunk>
    var onLevels: @MainActor @Sendable ([Float]) -> Void = { _ in }

    private let output: AsyncStream<Chunk>.Continuation
    private let queue = DispatchQueue(label: "whispr.reunion", qos: .userInitiated)
    /// À part : le démarrage du son du Mac attend la réponse à la demande d'accord.
    private let systemQueue = DispatchQueue(label: "whispr.reunion.mac")
    private var origin = 0.0
    private var mic = AudioTrack(), system = AudioTrack()
    private var pending: [Float] = []
    private var emitted = 0
    private var engine: AVAudioEngine?
    private var engineObserver: NSObjectProtocol?
    private var timer: DispatchSourceTimer?
    private var systemAudio: AnyObject?
    private let spectrum = Spectrum()
    private var stopped = false

    init() { (chunks, output) = AsyncStream.makeStream(of: Chunk.self) }

    func start(onError: @escaping @MainActor @Sendable (String) -> Void) {
        queue.async { [self] in
            origin = Self.now
            do { try startMicrophone() } catch {
                let message = error.localizedDescription
                Task { @MainActor in onError(message) }
                return
            }
            let timer = DispatchSource.makeTimerSource(queue: queue)
            timer.schedule(deadline: .now() + 1, repeating: 1)
            timer.setEventHandler { [weak self] in
                guard let self else { return }
                collect(until: elapsed - Self.delay)
            }
            timer.resume()
            self.timer = timer
            // Le micro d'abord : avec des AirPods, l'ordre inverse peut laisser le micro muet.
            systemQueue.async { [self] in startSystemAudio() }
        }
    }

    func stop() {
        queue.asyncAfter(deadline: .now() + 0.3) { [self] in
            guard !stopped else { return }
            stopped = true
            timer?.cancel()
            stopMicrophone()
            systemQueue.async { [self] in
                if #available(macOS 14.4, *) { (systemAudio as? SystemAudio)?.stop() }
                systemAudio = nil
            }
            collect(until: elapsed)
            if !pending.isEmpty { emit(pending.count) }
            output.finish()
        }
    }

    private static var now: Double { AVAudioTime.seconds(forHostTime: mach_absolute_time()) }
    private var elapsed: Int { Int((Self.now - origin) * Double(Self.rate)) }
    private func position(_ hostTime: UInt64) -> Int {
        Int((AVAudioTime.seconds(forHostTime: hostTime) - origin) * Double(Self.rate))
    }

    // MARK: Sources

    private func startMicrophone() throws {
        let engine = AVAudioEngine()
        let format = engine.inputNode.outputFormat(forBus: 0)
        guard let resampler = Resampler(from: format) else { throw Recorder.NoMicrophone() }
        self.engine = engine
        engine.inputNode.installTap(onBus: 0, bufferSize: 2048, format: format) { [weak self] buffer, time in
            guard let self else { return }
            let samples = resampler.convert(buffer)
            let host = time.isHostTimeValid ? time.hostTime : mach_absolute_time()
            let levels = spectrum.levels(Array(samples.suffix(Spectrum.size)))
            let send = onLevels
            Task { @MainActor in send(levels) }
            queue.async { self.mic.append(samples, at: self.position(host)) }
        }
        // Un casque branché ou débranché arrête le micro : on repart avec le nouveau.
        engineObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil
        ) { [weak self] _ in
            self?.queue.asyncAfter(deadline: .now() + 0.3) { self?.restartMicrophone() }
        }
        engine.prepare()
        try engine.start()
    }

    private func restartMicrophone() {
        guard !stopped else { return }
        stopMicrophone()
        do { try startMicrophone() } catch {
            NSLog("Réunion, micro : \(error.localizedDescription)")
            queue.asyncAfter(deadline: .now() + 2) { [weak self] in self?.restartMicrophone() }
        }
    }

    private func stopMicrophone() {
        if let engineObserver { NotificationCenter.default.removeObserver(engineObserver) }
        engineObserver = nil
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil
    }

    /// Sans l'accord ou avant macOS 14.4, la réunion continue avec le micro seul.
    private func startSystemAudio() {
        guard #available(macOS 14.4, *), !queue.sync(execute: { stopped }) else { return }
        let audio = SystemAudio(queue: queue) { [weak self] samples, host in
            guard let self, !stopped else { return }
            system.append(samples, at: position(host))
        }
        do {
            try audio.start()
            systemAudio = audio
        } catch { NSLog("Réunion, son du Mac : \(error)") }
    }

    // MARK: Mélange et découpe

    private func collect(until end: Int) {
        let count = end - emitted - pending.count
        guard count > 0 else { return }
        let voices = mic.take(count), others = system.take(count)
        pending.append(contentsOf: zip(voices, others).map { max(-1, min(1, $0 + $1)) })
        while pending.count >= Self.longest { emit(Self.quietest(in: pending)) }
    }

    private func emit(_ count: Int) {
        output.yield(Chunk(start: Double(emitted) / Double(Self.rate), samples: Array(pending[..<count])))
        pending.removeFirst(count)
        emitted += count
    }

    /// Le milieu du moment le plus calme dans la seconde moitié d'un morceau, pour ne pas couper un mot.
    static func quietest(in samples: [Float]) -> Int {
        let frame = rate / 5, end = min(samples.count, longest)
        let starts = stride(from: end / 2, to: end - frame, by: frame / 2)
        let best = starts.min { Voice.level(samples[$0..<$0 + frame]) < Voice.level(samples[$1..<$1 + frame]) }
        return (best ?? end - frame) + frame / 2
    }

    /// Découpe un son complet comme pendant une vraie réunion.
    static func split(_ samples: [Float]) -> [Chunk] {
        var rest = samples, start = 0, result: [Chunk] = []
        while !rest.isEmpty {
            let count = rest.count >= longest ? quietest(in: rest) : rest.count
            result.append(Chunk(start: Double(start) / Double(rate), samples: Array(rest[..<count])))
            rest.removeFirst(count)
            start += count
        }
        return result
    }
}

/// Une source sonore, calée sur l'horloge du Mac : les trous deviennent des silences.
struct AudioTrack {
    private static let tolerance = 1_600
    private var samples: [Float] = []
    private var base = 0
    private var end: Int { base + samples.count }

    mutating func append(_ new: [Float], at position: Int) {
        let gap = position - end
        if gap > Self.tolerance { samples.append(contentsOf: repeatElement(0, count: gap)) }
        samples.append(contentsOf: gap < -Self.tolerance ? new.dropFirst(-gap) : new[...])
    }

    mutating func take(_ count: Int) -> [Float] {
        let taken = Array(samples.prefix(count))
        samples.removeFirst(taken.count)
        base += count
        return taken + Array(repeating: 0, count: count - taken.count)
    }
}

/// Le son joué par le Mac, toutes apps confondues.
@available(macOS 14.4, *)
private final class SystemAudio {
    private struct Failure: Error { let step: String, status: OSStatus }

    private let queue: DispatchQueue
    private let onAudio: ([Float], UInt64) -> Void
    private var tap = AudioObjectID(kAudioObjectUnknown)
    private var device = AudioObjectID(kAudioObjectUnknown)
    private var process: AudioDeviceIOProcID?

    init(queue: DispatchQueue, onAudio: @escaping ([Float], UInt64) -> Void) {
        self.queue = queue
        self.onAudio = onAudio
    }

    func start() throws {
        do { try open() } catch {
            stop()
            throw error
        }
    }

    private func open() throws {
        let description = CATapDescription(monoGlobalTapButExcludeProcesses: [])
        description.name = "Whispr"
        description.isPrivate = true
        description.muteBehavior = .unmuted
        try check("écoute", AudioHardwareCreateProcessTap(description, &tap))

        var stream = AudioStreamBasicDescription()
        var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioTapPropertyFormat, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        try check("format", AudioObjectGetPropertyData(tap, &address, 0, nil, &size, &stream))
        guard let format = AVAudioFormat(streamDescription: &stream), let resampler = Resampler(from: format) else {
            throw Failure(step: "conversion", status: 0)
        }

        let settings: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Whispr",
            kAudioAggregateDeviceUIDKey: UUID().uuidString,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceTapListKey: [
                [kAudioSubTapUIDKey: description.uuid.uuidString, kAudioSubTapDriftCompensationKey: true],
            ],
        ]
        try check("appareil", AudioHardwareCreateAggregateDevice(settings as CFDictionary, &device))
        let onAudio = onAudio
        try check("lecture", AudioDeviceCreateIOProcIDWithBlock(&process, device, queue) { _, input, time, _, _ in
            guard let buffer = AVAudioPCMBuffer(pcmFormat: format, bufferListNoCopy: input) else { return }
            let valid = time.pointee.mFlags.contains(.hostTimeValid)
            onAudio(resampler.convert(buffer), valid ? time.pointee.mHostTime : mach_absolute_time())
        })
        try check("démarrage", AudioDeviceStart(device, process))
    }

    func stop() {
        if let process {
            AudioDeviceStop(device, process)
            AudioDeviceDestroyIOProcID(device, process)
        }
        process = nil
        if device != kAudioObjectUnknown { AudioHardwareDestroyAggregateDevice(device) }
        if tap != kAudioObjectUnknown { AudioHardwareDestroyProcessTap(tap) }
        device = AudioObjectID(kAudioObjectUnknown)
        tap = AudioObjectID(kAudioObjectUnknown)
    }

    private func check(_ step: String, _ status: OSStatus) throws {
        if status != noErr { throw Failure(step: step, status: status) }
    }
}
