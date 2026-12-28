import Foundation

struct Meeting: Codable, Identifiable, Equatable {
    struct Line: Codable, Equatable {
        let start: TimeInterval
        let text: String
    }

    var id = UUID()
    var date = Date()
    var duration: TimeInterval = 0
    var title = ""
    var lines: [Line] = []
    /// La version propre, écrite après la réunion.
    var notes: String?

    var transcript: String { lines.map(\.text).joined(separator: "\n") }
}

/// Niveaux de la voix pendant une réunion, à part pour ne pas redessiner toute la fenêtre.
@MainActor
final class MeetingLevels: ObservableObject {
    @Published var values = [Float](repeating: 0, count: Recorder.bandCount)
}

/// Les réunions : enregistrement, transcription au fil de l'eau, puis notes. Un fichier par réunion.
@MainActor
final class Meetings: ObservableObject {
    static let shared = Meetings()

    enum Work: Equatable { case transcribing, downloading(Double), writing, failed }

    @Published private(set) var all: [Meeting]
    @Published private(set) var recordingID: UUID?
    @Published private(set) var work: [UUID: Work] = [:]
    @Published private(set) var error: String?
    let levels = MeetingLevels()

    private var recorder: MeetingRecorder?
    private var transcription: Task<Void, Never>?
    private var writing: Task<Void, Never>?
    /// Empêche le Mac de se mettre en veille pendant une réunion.
    private var activity: NSObjectProtocol?

    private init() {
        try? FileManager.default.createDirectory(at: AppFolder.meetings, withIntermediateDirectories: true)
        let files = (try? FileManager.default.contentsOfDirectory(at: AppFolder.meetings, includingPropertiesForKeys: nil)) ?? []
        all = files.compactMap { (try? Data(contentsOf: $0)).flatMap { try? JSONDecoder().decode(Meeting.self, from: $0) } }
            .filter { !$0.lines.isEmpty }
            .sorted { $0.date > $1.date }
    }

    var recording: Meeting? { all.first { $0.id == recordingID } }

    // MARK: Enregistrement

    func toggle() {
        if recordingID == nil { start() } else { Task { await stop() } }
    }

    func start() {
        guard recordingID == nil else { return }
        guard Store.shared.micAllowed else { return Permissions.askMicrophone() }
        error = nil
        let meeting = Meeting(), id = meeting.id
        all.insert(meeting, at: 0)
        recordingID = id
        activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleSystemSleepDisabled], reason: "Meeting")

        let recorder = MeetingRecorder()
        self.recorder = recorder
        recorder.onLevels = { [levels] in levels.values = $0 }
        recorder.start { [weak self] message in
            guard let self, recordingID == id else { return }
            Task {
                await self.stop()
                self.error = message
            }
        }
        transcription = Task {
            for await chunk in recorder.chunks { await transcribe(chunk, id) }
        }
        Task { _ = try? await Writer.shared.download() }
    }

    func stop(writesNotes: Bool = true) async {
        guard let id = recordingID, let recorder else { return }
        update(id) { $0.duration = Date().timeIntervalSince($0.date) }
        recordingID = nil
        self.recorder = nil
        work[id] = .transcribing
        recorder.stop()
        await transcription?.value
        if let activity { ProcessInfo.processInfo.endActivity(activity) }
        activity = nil
        work[id] = nil
        guard let meeting = all.first(where: { $0.id == id }) else { return }
        if meeting.lines.isEmpty {
            delete(id)
            error = "Nothing heard"
        } else if writesNotes {
            write(id)
        }
    }

    private func transcribe(_ chunk: MeetingRecorder.Chunk, _ id: UUID) async {
        guard Voice.isPresent(in: chunk.samples) else { return }
        var text = "…"
        // Un second essai, par exemple si le modèle finissait de se télécharger.
        for _ in 1...2 {
            do {
                let raw = try await Engine.shared.transcribe(chunk.samples, with: Store.shared.model, verbatim: true)
                text = Corrector.apply(Store.shared.words, to: raw)
                break
            } catch { NSLog("Réunion, transcription : \(error)") }
        }
        if !text.isEmpty { update(id) { $0.lines.append(.init(start: chunk.start, text: text)) } }
    }

    // MARK: Notes

    /// Reprend les notes d'une réunion interrompue, par exemple si l'app a été quittée.
    func resume() {
        for meeting in all where meeting.notes == nil { write(meeting.id) }
    }

    func write(_ id: UUID) {
        work[id] = .writing
        let previous = writing
        writing = Task {
            await previous?.value
            guard let meeting = all.first(where: { $0.id == id }) else { return }
            do {
                _ = try await Writer.shared.download { fraction in
                    if self.work[id] != nil, fraction < 1 { self.work[id] = .downloading(fraction) }
                }
                work[id] = .writing
                let notes = try await Writer.shared.notes(for: meeting.transcript)
                update(id) {
                    $0.notes = notes.body
                    if $0.title.isEmpty { $0.title = notes.title }
                }
                work[id] = nil
            } catch {
                NSLog("Réunion, notes : \(error)")
                work[id] = .failed
            }
        }
    }

    // MARK: Fichiers

    func add(_ meeting: Meeting) {
        all.insert(meeting, at: 0)
        save(meeting)
    }

    func rename(_ id: UUID, _ title: String) { update(id) { $0.title = title } }

    func delete(_ id: UUID) {
        guard id != recordingID else { return }
        all.removeAll { $0.id == id }
        work[id] = nil
        try? FileManager.default.removeItem(at: file(id))
    }

    private func update(_ id: UUID, _ change: (inout Meeting) -> Void) {
        guard let index = all.firstIndex(where: { $0.id == id }) else { return }
        change(&all[index])
        // Pendant la réunion, la durée suit les morceaux transcrits, au cas où l'app s'arrête.
        if id == recordingID { all[index].duration = Date().timeIntervalSince(all[index].date) }
        save(all[index])
    }

    private func save(_ meeting: Meeting) {
        do { try JSONEncoder().encode(meeting).write(to: file(meeting.id), options: .atomic) } catch {
            NSLog("Réunion, fichier : \(error)")
        }
    }

    private func file(_ id: UUID) -> URL { AppFolder.meetings.appendingPathComponent("\(id.uuidString).json") }
}
