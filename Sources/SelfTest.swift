import MLX
import MLXAudioCore
import SwiftUI

/// Contrôle de chaque version : `Whispr --selftest voix.aiff reunion.aiff dossier`.
/// Vérifie la correction des mots, dessine les pages, transcrit un son avec les deux modèles et rédige les notes d'une réunion.
/// Travaille dans un dossier temporaire : l'historique, les mots et les réunions du Mac ne sont pas touchés.
@MainActor
struct SelfTest {
    let audio: URL, meeting: URL, output: URL

    init?(_ arguments: [String]) {
        guard arguments.count == 5, arguments[1] == "--selftest" else { return nil }
        audio = URL(fileURLWithPath: arguments[2])
        meeting = URL(fileURLWithPath: arguments[3])
        output = URL(fileURLWithPath: arguments[4], isDirectory: true)
    }

    func run() async -> Bool {
        var passed = checkCorrector()
        passed = checkShortcuts() && passed
        passed = checkMeetingParts() && passed
        do {
            try drawPages()
            passed = try await checkModels() && passed
            passed = try await checkMeeting() && passed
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

    /// Coupes, calage des sources, statistiques et lecture des notes, sans modèle.
    private func checkMeetingParts() -> Bool {
        let rate = MeetingRecorder.rate
        // 70 s de bruit, avec un silence à 20 s et un autre à 45 s.
        let sound = (0..<70 * rate).map { i -> Float in
            let second = Double(i) / Double(rate)
            return (20..<20.5).contains(second) || (45..<45.5).contains(second) ? 0 : Float.random(in: -0.1...0.1)
        }
        let chunks = MeetingRecorder.split(sound)
        var track = AudioTrack()
        track.append([1, 1], at: 0)
        track.append([1], at: 5_000)
        let filled = track.take(6_000)

        let today = Date()
        Stats.shared.add("un deux trois !", seconds: 1, date: today)
        Stats.shared.add("quatre", seconds: 1, date: today.addingTimeInterval(-86_400))
        let notes = Writer.parse("<think>\n</think>\n# **Budget 2027.**\nOn garde le **budget**.\n## Key points\n- Rien")

        let withoutSteps = Writer.parse("# Musée\nUne visite.\n## Key points\n- Billet à douze euros\n\n## Next steps\n- Aucun.")
        let shortStep = Writer.parse("# Appel\nUn point.\n## Next steps\n- Appeler Léa")

        let results = [
            "coupes": chunks.count == 3 && abs(chunks[1].start - 20.25) < 0.3 && abs(chunks[2].start - 45.25) < 0.3
                && chunks.reduce(0) { $0 + $1.samples.count } == sound.count,
            "calage": filled.count == 6_000 && filled[1] == 1 && filled[2] == 0 && filled[5_000] == 1,
            "statistiques": Stats.shared.words == 4 && Stats.shared.streak() == 2,
            "notes": notes == Writer.Notes(title: "Budget 2027", body: "On garde le budget.\n## Key points\n- Rien"),
            "notes sans suite": withoutSteps.body == "Une visite.\n## Key points\n- Billet à douze euros"
                && shortStep.body.hasSuffix("- Appeler Léa"),
            "versions": Updater.isNewer("1.10", than: "1.9") && Updater.isNewer("1.1", than: "1.0.7")
                && !Updater.isNewer("1.1", than: "1.1") && !Updater.isNewer("1.0.9", than: "1.1"),
            "parties": Writer.parts(of: "aaa\nbbb\nccc", length: 8) == ["aaa\nbbb", "ccc"],
        ]
        for (name, passed) in results where !passed { print("ÉCHEC réunion : \(name)") }
        print("Réunion, calculs : \(results.values.allSatisfy { $0 } ? "OK" : "ÉCHEC")")
        return results.values.allSatisfy { $0 }
    }

    private func checkMeeting() async throws -> Bool {
        let samples = try loadAudioArray(from: meeting, sampleRate: 16_000).1.asArray(Float.self)
        var start = Date()
        var lines: [String] = []
        for chunk in MeetingRecorder.split(samples) where Voice.isPresent(in: chunk.samples) {
            lines.append(try await Engine.shared.transcribe(chunk.samples, with: .nano, verbatim: true))
        }
        print("Réunion de \(samples.count / 16_000) s, transcrite en \(String(format: "%.1f", Date().timeIntervalSince(start))) s")
        print(lines.map { "→ \($0)" }.joined(separator: "\n"))
        _ = try await Writer.shared.download()
        Memory.peakMemory = 0
        start = Date()
        let notes = try await Writer.shared.notes(for: lines.joined(separator: "\n"))
        let elapsed = Date().timeIntervalSince(start)
        // Le modèle est retiré de la mémoire juste après la réponse.
        try await Task.sleep(for: .seconds(1))
        print("""
            Notes en \(String(format: "%.1f", elapsed)) s, pic \(Memory.peakMemory / 1_000_000) Mo, \
            puis \(Memory.activeMemory / 1_000_000) Mo
            # \(notes.title)
            \(notes.body)
            """)
        let passed = !notes.title.isEmpty && notes.body.contains("- ")
        if !passed { print("ÉCHEC notes incomplètes") }
        return passed
    }

    /// Des exemples inventés, pour que les captures montrent l'app remplie.
    private func addExamples() {
        let now = Date()
        for (index, text) in [
            "Je pars maintenant, je suis là dans dix minutes.",
            "Penser à acheter du café, des citrons et du papier cadeau.",
            "Bonjour Camille, merci pour ton message. On se voit jeudi à 14 heures ?",
        ].enumerated() { Store.shared.add(text, seconds: Double(3 + index)) }
        Store.shared.words = ["Maëlys", "Kubernetes", "Figma"]
        for day in 0..<12 where day != 6 {
            let text = Array(repeating: "mot", count: 120 + day * 53 % 340).joined(separator: " ")
            Stats.shared.add(text, seconds: 60, date: now.addingTimeInterval(-86_400 * Double(day)))
        }
        Meetings.shared.add(Meeting(date: now.addingTimeInterval(-90_000), duration: 1_510, title: "Choix du local", lines: [.init(start: 0, text: "Bonjour.")], notes: "Rien."))
        Meetings.shared.add(Meeting(
            date: now.addingTimeInterval(-7_200), duration: 2_340, title: "Lancement du site",
            lines: [.init(start: 0, text: "Bonjour à tous, on commence par le site.")],
            notes: """
                Le site est prêt et sera mis en ligne jeudi, après une dernière relecture.
                ## Key points
                - La page d'accueil est validée.
                - Les photos arrivent mercredi.
                ## Next steps
                - Léa relit les textes avant mercredi soir.
                - Tom met le site en ligne jeudi matin.
                """))
    }

    private func drawPages() throws {
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        addExamples()
        for page in Page.allCases {
            Navigation.shared.page = page
            Navigation.shared.meeting = nil
            try draw(MainView(), "\(page)", NSSize(width: 780, height: 580))
        }
        Navigation.shared.page = .meetings
        Navigation.shared.meeting = Meetings.shared.all.first?.id
        try draw(MainView(), "meeting", NSSize(width: 780, height: 580))
        Navigation.shared.meeting = nil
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
