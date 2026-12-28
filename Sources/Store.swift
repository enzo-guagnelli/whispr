import AppKit
import ServiceManagement

enum ModelChoice: String, CaseIterable, Identifiable {
    case nano, whisper
    var id: String { rawValue }

    var name: String {
        switch self {
        case .nano: "Cohere Transcribe 2 Nano"
        case .whisper: "Whisper Turbo"
        }
    }

    var detail: String {
        switch self {
        case .nano: "Recommended"
        case .whisper: "Most languages"
        }
    }

    /// Mémoire mesurée pendant une dictée (voir SelfTest).
    var memory: String {
        switch self {
        case .nano: "0.6 GB"
        case .whisper: "1.6 GB"
        }
    }

    var repo: String {
        switch self {
        case .nano: "nativ-community/cohere-transcribe-2.0-nano-8bit"
        case .whisper: "mlx-community/whisper-large-v3-turbo-asr-8bit"
        }
    }
}

enum ModelState: Equatable {
    case downloading(Double), loading, ready, failed(String)
}

struct Transcript: Codable, Identifiable {
    var id = UUID()
    var date = Date()
    let text: String
}

enum AppFolder {
    /// Le contrôle automatique travaille dans son propre dossier, jamais sur les vraies données.
    static let isTest = CommandLine.arguments.contains("--selftest")
    static let defaults = isTest ? UserDefaults(suiteName: "perso.whispr.test")! : .standard
    private static let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Whispr", isDirectory: true)
    static let root: URL = {
        let url = isTest
            ? FileManager.default.temporaryDirectory.appendingPathComponent("Whispr-\(UUID().uuidString)", isDirectory: true)
            : support
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }()
    static let models = support.appendingPathComponent("Models", isDirectory: true)
    static let meetings = root.appendingPathComponent("Meetings", isDirectory: true)
    static let stats = root.appendingPathComponent("stats.json")
    static let history = root.appendingPathComponent("historique.json")
}

/// Réglages, historique et état du modèle, partagés par toutes les pages.
@MainActor
final class Store: ObservableObject {
    static let shared = Store()
    private static let historyLimit = 200
    private let defaults = AppFolder.defaults

    @Published var shortcut: Shortcut { didSet { save(shortcut, "shortcut") } }
    @Published var words: [String] { didSet { defaults.set(words, forKey: "words") } }
    /// Le micro du Mac même avec des AirPods, qui mettent une à deux secondes à écouter.
    @Published var usesMacMicrophone: Bool { didSet { defaults.set(usesMacMicrophone, forKey: "macMicrophone") } }
    @Published private(set) var history: [Transcript]
    @Published private(set) var modelState: ModelState = .loading
    // Vrais par défaut, pour ne pas afficher la demande d'accord le temps de la première vérification.
    @Published var micAllowed = true
    @Published var keyboardAllowed = true
    @Published var model: ModelChoice {
        didSet {
            guard model != oldValue else { return }
            defaults.set(model.rawValue, forKey: "model")
            prepareModel()
        }
    }

    private init() {
        shortcut = defaults.data(forKey: "shortcut")
            .flatMap { try? JSONDecoder().decode(Shortcut.self, from: $0) } ?? .rightCommand
        words = defaults.stringArray(forKey: "words") ?? []
        usesMacMicrophone = defaults.object(forKey: "macMicrophone") as? Bool ?? true
        model = defaults.string(forKey: "model").flatMap(ModelChoice.init) ?? .nano
        history = (try? Data(contentsOf: AppFolder.history))
            .flatMap { try? JSONDecoder().decode([Transcript].self, from: $0) } ?? []
    }

    private func save<T: Encodable>(_ value: T, _ key: String) {
        defaults.set(try? JSONEncoder().encode(value), forKey: key)
    }

    // MARK: Historique

    func add(_ text: String, seconds: TimeInterval) {
        Stats.shared.add(text, seconds: seconds)
        history.insert(Transcript(text: text), at: 0)
        history = Array(history.prefix(Self.historyLimit))
        saveHistory()
    }

    func delete(_ transcript: Transcript) {
        history.removeAll { $0.id == transcript.id }
        saveHistory()
    }

    private func saveHistory() {
        try? JSONEncoder().encode(history).write(to: AppFolder.history, options: .atomic)
    }

    // MARK: Modèle

    func prepareModel() {
        let choice = model
        modelState = .loading
        Task {
            do {
                try await Engine.shared.prepare(choice) { fraction in
                    if self.model == choice { self.modelState = .downloading(fraction) }
                } onDownloaded: {
                    if self.model == choice { self.modelState = .loading }
                }
                if model == choice { modelState = .ready }
            } catch {
                if model == choice { modelState = .failed(error.localizedDescription) }
            }
        }
    }

    // MARK: Ouverture au démarrage

    /// Lire ou changer ce réglage interroge macOS, ce qui prend du temps : jamais sur le fil de l'interface.
    @Published private(set) var opensAtLogin = false

    func refreshLogin() {
        Task.detached {
            let enabled = SMAppService.mainApp.status == .enabled
            await MainActor.run { if self.opensAtLogin != enabled { self.opensAtLogin = enabled } }
        }
    }

    func setOpensAtLogin(_ enabled: Bool) {
        opensAtLogin = enabled
        Task.detached {
            do {
                if enabled { try SMAppService.mainApp.register() } else { try await SMAppService.mainApp.unregister() }
            } catch { NSLog("Ouverture au démarrage : \(error.localizedDescription)") }
            await self.refreshLogin()
        }
    }

    /// Activé une seule fois, au premier lancement depuis Applications. Ensuite, l'utilisateur décide.
    func enableLoginOnFirstLaunch() {
        guard !defaults.bool(forKey: "loginConfigured"),
              Bundle.main.bundlePath.hasPrefix("/Applications/") else { return refreshLogin() }
        defaults.set(true, forKey: "loginConfigured")
        setOpensAtLogin(true)
    }
}
