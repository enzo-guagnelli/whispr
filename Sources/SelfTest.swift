import MLX
import MLXAudioCore
import SwiftUI

/// Contrôle lancé par GitHub à chaque version : `Whispr --selftest voix.aiff dossier`.
/// Vérifie la correction des mots, dessine les pages et transcrit un son avec les deux modèles.
@MainActor
struct SelfTest {
    let audio: URL, output: URL

    init?(_ arguments: [String]) {
        guard arguments.count == 4, arguments[1] == "--selftest" else { return nil }
        audio = URL(fileURLWithPath: arguments[2])
        output = URL(fileURLWithPath: arguments[3], isDirectory: true)
    }

    func run() async -> Bool {
        var passed = checkCorrector()
        do {
            try drawPages()
            passed = try await checkModels() && passed
        } catch {
            print("ÉCHEC \(error)")
            passed = false
        }
        return passed
    }

    private func checkCorrector() -> Bool {
        let cases: [([String], String, String)] = [
            (["Zylofex"], "J'ai ouvert zilofex hier.", "J'ai ouvert Zylofex hier."),
            (["Kévin Guage"], "Demande à kevin gage, vite.", "Demande à Kévin Guage, vite."),
            (["DATA VAJE"], "Je prépare le data vage demain.", "Je prépare le DATA VAJE demain."),
            (["Montreuilais"], "Le montreuillais arrive.", "Le Montreuilais arrive."),
            (["Mage"], "Tourne la page. Une image.", "Tourne la page. Une image."),
            (["Data Vaje"], "Voici la data. Vage idée.", "Voici la data. Vage idée."),
            ([], "Rien ne change.", "Rien ne change."),
        ]
        var passed = true
        for (words, text, expected) in cases {
            let result = Corrector.apply(words, to: text)
            if result != expected { print("ÉCHEC mots : « \(result) » au lieu de « \(expected) »"); passed = false }
        }
        print("Correction des mots : \(passed ? "OK" : "ÉCHEC")")
        return passed
    }

    private func checkModels() async throws -> Bool {
        let samples = try loadAudioArray(from: audio, sampleRate: 16_000).1.asArray(Float.self)
        var passed = true
        for choice in ModelChoice.allCases {
            try await Engine.shared.prepare(choice)
            Memory.peakMemory = 0
            let start = Date()
            let text = try await Engine.shared.transcribe(samples, with: choice)
            print("""
                \(choice.name) : \(String(format: "%.2f", Date().timeIntervalSince(start))) s \
                pour \(samples.count / 16_000) s de voix, modèle \(Memory.activeMemory / 1_000_000) Mo, \
                pic \(Memory.peakMemory / 1_000_000) Mo
                → \(text)
                """)
            if !text.lowercased().contains("réunion") { print("ÉCHEC mot attendu absent"); passed = false }
        }
        return passed
    }

    private func drawPages() throws {
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        for page in Page.allCases {
            try draw(MainView(page: page), "\(page)", NSSize(width: 760, height: 520))
        }
        let model = Overlay.Model()
        model.content = .listening([0.2, 0.5, 0.9, 0.7, 1, 0.6, 0.8, 0.5, 0.6, 0.3, 0.4, 0.2, 0.1])
        try draw(OverlayView(model: model), "barre", NSSize(width: 360, height: 60))
    }

    private func draw(_ view: some View, _ name: String, _ size: NSSize) throws {
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: .borderless, backing: .buffered, defer: false)
        let host = NSHostingView(rootView: view)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        guard let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
        host.cacheDisplay(in: host.bounds, to: bitmap)
        try bitmap.representation(using: .png, properties: [:])?.write(to: output.appendingPathComponent("\(name).png"))
    }
}
