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
        passed = checkShortcuts() && passed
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

    private func checkShortcuts() -> Bool {
        func keys(_ codes: Int64...) -> Shortcut { Shortcut(keys: codes.map { .init(code: $0, name: "\($0)") }) }
        // 63 : fn, 59 : ⌃ gauche, 35 : P, 37 : L, 8 : C. Un nombre négatif est un relâchement.
        let cases: [(Shortcut, [Int64], [ShortcutTracker.Change])] = [
            (keys(63), [63, -63], [.down, .up]),
            (keys(63), [63, 8, -8, -63, 63], [.down, .interrupted, .none, .none, .down]),
            (keys(63), [63, 59, -59, -63], [.down, .interrupted, .none, .none]),
            (keys(63, 59), [63, 59, -59, 59, -63], [.none, .down, .up, .down, .up]),
            (keys(63, 35, 37), [63, 35, 37, -35, -37, -63], [.none, .none, .down, .up, .none, .none]),
            (keys(63, 59), [8, -8, 59, 63], [.none, .none, .none, .down]),
        ]
        var passed = keys(63, 35, 37).isAllowed && !keys(35, 37).isAllowed && !keys(55, 8).isAllowed
        let old = Data(#"{"keyCode":63,"modifiers":0,"label":"fn"}"#.utf8)
        passed = (try? JSONDecoder().decode(Shortcut.self, from: old))?.label == "fn" && passed
        for (index, (shortcut, events, expected)) in cases.enumerated() {
            var tracker = ShortcutTracker()
            let result = events.map { $0 > 0 ? tracker.press($0, shortcut) : tracker.release(-$0) }
            if result != expected { print("ÉCHEC raccourci \(index) : \(result)"); passed = false }
        }
        print("Raccourcis : \(passed ? "OK" : "ÉCHEC")")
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
            Navigation.shared.page = page
            try draw(MainView(), "\(page)", NSSize(width: 780, height: 580))
        }
        timePageChanges()
        let model = Overlay.Model()
        model.content = .listening([0.3, 0.6, 1, 0.7, 0.9, 0.5, 0.7, 0.4, 0.2])
        try draw(OverlayView(model: model), "barre", NSSize(width: 360, height: 34))
    }

    /// Un changement de page doit tenir dans quelques images à l'écran.
    private func timePageChanges() {
        let host = NSHostingView(rootView: MainView())
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 780, height: 580), styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = host
        for round in 1...2 {
            for page in Page.allCases {
                let start = Date()
                Navigation.shared.page = page
                RunLoop.main.run(until: Date())
                host.layoutSubtreeIfNeeded()
                window.displayIfNeeded()
                print("Page \(page.rawValue), passage \(round) : \(String(format: "%.1f", Date().timeIntervalSince(start) * 1000)) ms")
            }
        }
    }

    private func draw(_ view: some View, _ name: String, _ size: NSSize) throws {
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: .borderless, backing: .buffered, defer: false)
        let host = NSHostingView(rootView: view)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        // Deux pixels par point, comme sur un écran Retina.
        guard let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(size.width) * 2, pixelsHigh: Int(size.height) * 2,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return }
        bitmap.size = size
        host.cacheDisplay(in: host.bounds, to: bitmap)
        try bitmap.representation(using: .png, properties: [:])?.write(to: output.appendingPathComponent("\(name).png"))
    }
}
