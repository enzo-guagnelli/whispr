import AppKit
import CryptoKit

/// Cherche une nouvelle version sur le site, et l'installe à la demande.
/// L'app télécharge elle-même le fichier : macOS ne le bloque donc pas comme un téléchargement du navigateur.
@MainActor
final class Updater: ObservableObject {
    static let shared = Updater()
    /// WHISPR_UPDATES remplace l'adresse du site pour essayer une mise à jour en local.
    private static let site = ProcessInfo.processInfo.environment["WHISPR_UPDATES"].flatMap(URL.init)
        ?? URL(string: "https://getwhispr.vercel.app/")!
    private static let interval: TimeInterval = 6 * 3600

    /// Le contenu de version.json, publié à côté de Whispr.dmg.
    struct Release: Codable, Equatable, Sendable {
        let version: String
        let sha256: String
    }

    enum State: Equatable { case none, available, installing, failed }

    @Published private(set) var state = State.none
    private var release: Release?

    static var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    static func isNewer(_ version: String, than current: String) -> Bool {
        version.compare(current, options: .numeric) == .orderedDescending
    }

    func start() {
        check()
        Timer.scheduledTimer(withTimeInterval: Self.interval, repeats: true) { _ in
            MainActor.assumeIsolated { Updater.shared.check() }
        }
    }

    private func check() {
        guard state != .installing else { return }
        Task {
            let request = URLRequest(url: Self.site.appendingPathComponent("version.json"), cachePolicy: .reloadIgnoringLocalCacheData)
            guard let (data, _) = try? await URLSession.shared.data(for: request),
                  let release = try? JSONDecoder().decode(Release.self, from: data),
                  Self.isNewer(release.version, than: Self.currentVersion), state != .installing else { return }
            self.release = release
            state = .available
        }
    }

    func install() {
        guard let release, state != .installing, Meetings.shared.recordingID == nil else { return }
        let app = Bundle.main.bundleURL
        // Lancée depuis le DMG ou un dossier protégé, l'app ne peut pas se remplacer : on ouvre le site.
        guard !app.path.contains("/AppTranslocation/"), !app.path.hasPrefix("/Volumes/"),
              FileManager.default.isWritableFile(atPath: app.deletingLastPathComponent().path) else {
            NSWorkspace.shared.open(Self.site)
            return
        }
        state = .installing
        Task {
            do {
                try await Self.replace(app, with: release, from: Self.site.appendingPathComponent("Whispr.dmg"))
                // Une réunion a pu commencer pendant le téléchargement : on ne la coupe pas, et le bouton reste là pour plus tard.
                guard Meetings.shared.recordingID == nil else {
                    state = .available
                    return
                }
                try Self.relaunch(app)
            } catch {
                NSLog("Mise à jour : \(error)")
                state = .failed
            }
        }
    }

    private struct Failure: Error { let step: String }

    private nonisolated static func replace(_ app: URL, with release: Release, from source: URL) async throws {
        let files = FileManager.default
        let folder = try files.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: app, create: true)
        defer { try? files.removeItem(at: folder) }

        let request = URLRequest(url: source, cachePolicy: .reloadIgnoringLocalCacheData)
        let (download, _) = try await URLSession.shared.download(for: request)
        let image = folder.appendingPathComponent("Whispr.dmg")
        try files.moveItem(at: download, to: image)
        let sum = SHA256.hash(data: try Data(contentsOf: image, options: .mappedIfSafe)).map { String(format: "%02x", $0) }.joined()
        guard sum == release.sha256.lowercased() else { throw Failure(step: "empreinte") }

        let volume = folder.appendingPathComponent("volume", isDirectory: true)
        let new = folder.appendingPathComponent("Whispr.app", isDirectory: true)
        try run("/usr/bin/hdiutil", "attach", image.path, "-nobrowse", "-readonly", "-noautoopen", "-mountpoint", volume.path)
        defer { try? run("/usr/bin/hdiutil", "detach", volume.path, "-force") }
        try run("/usr/bin/ditto", volume.appendingPathComponent("Whispr.app").path, new.path)

        try run("/usr/bin/codesign", "--verify", "--strict", new.path)
        guard let bundle = Bundle(url: new), bundle.bundleIdentifier == Bundle.main.bundleIdentifier,
              bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String == release.version else {
            throw Failure(step: "version")
        }
        _ = try files.replaceItemAt(app, withItemAt: new)
    }

    /// Attend que cette version soit fermée, puis ouvre la nouvelle.
    private static func relaunch(_ app: URL) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", "while kill -0 $0 2>/dev/null; do sleep 0.2; done; open \"$1\"",
                             String(ProcessInfo.processInfo.processIdentifier), app.path]
        try process.run()
        NSApp.terminate(nil)
    }

    private nonisolated static func run(_ tool: String, _ arguments: String...) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw Failure(step: tool) }
    }
}
