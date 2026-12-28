import AVFoundation
import AppKit

/// Relie la touche, le micro, le modèle et le collage.
@MainActor
final class Dictation {
    static let shared = Dictation()

    /// En dessous de cette durée, un appui est un « tap » et on attend le second.
    private static let tapDuration: TimeInterval = 0.35
    private static let maxDuration: Duration = .seconds(600)

    private enum Phase { case idle, recording, transcribing }

    let hotkey = Hotkey()
    private let recorder = Recorder()
    private let overlay = Overlay()
    private var phase = Phase.idle
    private var handsFree = false
    private var ignoreNextUp = false
    private var pressedAt = Date()
    private var secondTapTimer: Task<Void, Never>?
    private var limitTimer: Task<Void, Never>?
    /// Change à chaque début, fin ou annulation : un résultat périmé est ignoré.
    private var session = 0

    private init() {
        recorder.onLevels = { [weak self] levels in
            if self?.phase == .recording { self?.overlay.show(.listening(levels)) }
        }
        hotkey.onDown = { [weak self] in self?.keyDown() }
        hotkey.onUp = { [weak self] in self?.keyUp() }
        hotkey.onInterrupted = { [weak self] in
            guard let self, phase == .recording, !handsFree else { return }
            cancel()
        }
        hotkey.onEscape = { [weak self] in
            guard let self, phase != .idle else { return false }
            cancel()
            return true
        }
    }

    private func keyDown() {
        ignoreNextUp = false
        switch phase {
        case .idle:
            start()
        case .recording where secondTapTimer != nil:
            secondTapTimer?.cancel()
            secondTapTimer = nil
            handsFree = true
            ignoreNextUp = true
        case .recording:
            ignoreNextUp = true
            if handsFree { finish() }
        case .transcribing:
            ignoreNextUp = true
        }
    }

    private func keyUp() {
        if ignoreNextUp { ignoreNextUp = false; return }
        guard phase == .recording, !handsFree else { return }
        if Date().timeIntervalSince(pressedAt) >= Self.tapDuration { return finish() }
        secondTapTimer = Task {
            try? await Task.sleep(for: .seconds(Self.tapDuration))
            if !Task.isCancelled { cancel() }
        }
    }

    private func start() {
        guard Store.shared.micAllowed else {
            Permissions.askMicrophone()
            return overlay.flash("Autorise le micro pour dicter")
        }
        switch Store.shared.modelState {
        case .downloading(let fraction):
            return overlay.flash("Modèle en téléchargement : \(Int(fraction * 100)) %")
        case .failed:
            Store.shared.prepareModel()
            return overlay.flash("Modèle indisponible, nouvel essai…")
        case .loading, .ready:
            break
        }

        session += 1
        let current = session
        phase = .recording
        handsFree = false
        pressedAt = Date()
        overlay.show(.listening(Array(repeating: 0, count: Recorder.bandCount)))
        recorder.start { [weak self] message in
            guard let self, session == current else { return }
            cancel()
            overlay.flash(message)
        }
        // Recharge le modèle pendant que tu parles, s'il avait été retiré de la mémoire.
        let choice = Store.shared.model
        Task { try? await Engine.shared.prepare(choice) }
        limitTimer = Task {
            try? await Task.sleep(for: Self.maxDuration)
            if !Task.isCancelled, session == current { finish() }
        }
    }

    private func stopTimers() {
        secondTapTimer?.cancel()
        secondTapTimer = nil
        limitTimer?.cancel()
        limitTimer = nil
    }

    private func cancel() {
        stopTimers()
        session += 1
        phase = .idle
        recorder.cancel()
        overlay.hide()
    }

    private func finish() {
        stopTimers()
        phase = .transcribing
        overlay.show(.thinking)
        let current = session
        let choice = Store.shared.model
        Task {
            let samples = await recorder.finish()
            guard session == current else { return }
            guard Self.containsVoice(samples) else {
                phase = .idle
                return overlay.flash("Rien entendu")
            }
            do {
                let raw = try await Engine.shared.transcribe(samples, with: choice)
                guard session == current else { return }
                let text = Corrector.apply(Store.shared.words, to: raw)
                phase = .idle
                guard !text.isEmpty else { return overlay.flash("Rien entendu") }
                overlay.hide()
                Store.shared.add(text)
                Paster.paste(text)
            } catch {
                guard session == current else { return }
                phase = .idle
                overlay.flash("La transcription a échoué")
                NSLog("Transcription : \(error)")
            }
        }
    }

    /// Évite que le modèle invente une phrase à partir d'un silence.
    private static func containsVoice(_ samples: [Float]) -> Bool {
        let frame = 1_600
        guard samples.count >= 2 * frame else { return false }
        return stride(from: 0, to: samples.count - frame, by: frame).contains { start in
            let energy = samples[start..<start + frame].reduce(Float(0)) { $0 + $1 * $1 }
            return (energy / Float(frame)).squareRoot() > 0.003
        }
    }
}

@MainActor
enum Permissions {
    static func refresh() {
        // Lire l'accord Micro bloque une quinzaine de millisecondes : on le fait hors du fil de l'interface.
        Task.detached {
            let mic = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
            let trusted = AXIsProcessTrusted()
            await MainActor.run {
                let store = Store.shared
                // La touche ne marche que si la surveillance du clavier a vraiment démarré.
                let keyboard = trusted && Dictation.shared.hotkey.start()
                if store.micAllowed != mic { store.micAllowed = mic }
                if store.keyboardAllowed != keyboard { store.keyboardAllowed = keyboard }
            }
        }
    }

    static func refreshIfMissing() {
        if !Store.shared.micAllowed || !Store.shared.keyboardAllowed { refresh() }
    }

    static func askMicrophone() {
        if AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined {
            AVCaptureDevice.requestAccess(for: .audio) { _ in Task { @MainActor in refresh() } }
        } else {
            open("Privacy_Microphone")
        }
    }

    static func askKeyboard() {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        if !AXIsProcessTrustedWithOptions(options) { open("Privacy_Accessibility") }
    }

    private static func open(_ pane: String) {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)")!)
    }
}
