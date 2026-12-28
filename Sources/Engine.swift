import Foundation
import HuggingFace
import MLX
import MLXAudioCore
import MLXAudioSTT

/// Télécharge, garde en mémoire et fait tourner le modèle choisi. Un seul modèle chargé à la fois.
actor Engine {
    static let shared = Engine()
    private static let idleDelay: Duration = .seconds(600)

    private final class Loaded: @unchecked Sendable {
        let choice: ModelChoice
        let model: any STTGenerationModel
        init(_ choice: ModelChoice, _ model: any STTGenerationModel) {
            self.choice = choice
            self.model = model
        }
    }

    private var loaded: Loaded?
    private var loading: (id: UUID, choice: ModelChoice, task: Task<Loaded, Error>)?
    private var idleTimer: Task<Void, Never>?

    func prepare(
        _ choice: ModelChoice,
        onProgress: @escaping @MainActor @Sendable (Double) -> Void = { _ in },
        onDownloaded: @escaping @MainActor @Sendable () -> Void = {}
    ) async throws {
        _ = try await model(choice, onProgress, onDownloaded)
    }

    /// `verbatim` garde les hésitations, pour la transcription brute des réunions.
    func transcribe(_ samples: [Float], with choice: ModelChoice, verbatim: Bool = false) async throws -> String {
        let current = try await model(choice)
        defer { Memory.clearCache() }
        let audio = MLXArray(samples)
        let text: String
        if let cohere = current.model as? CohereTranscribe2Model {
            text = try cohere.generate(
                audio: audio,
                generationParameters: STTGenerateParameters(maxTokens: 1024, language: "auto"),
                options: CohereTranscribe2Options(transcriptMode: verbatim ? .verbatim : .clean)
            ).text
        } else {
            text = current.model.generate(audio: audio).text
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func unload() {
        loaded = nil
        Memory.clearCache()
    }

    private func model(
        _ choice: ModelChoice,
        _ onProgress: @escaping @MainActor @Sendable (Double) -> Void = { _ in },
        _ onDownloaded: @escaping @MainActor @Sendable () -> Void = {}
    ) async throws -> Loaded {
        scheduleUnload()
        if let loaded, loaded.choice == choice { return loaded }
        if let loading, loading.choice == choice { return try await loading.task.value }

        loading?.task.cancel()
        unload()
        let id = UUID()
        let task = Task { try await Self.load(choice, onProgress, onDownloaded) }
        loading = (id, choice, task)
        defer { if loading?.id == id { loading = nil } }
        let result = try await task.value
        if loading?.id == id { loaded = result }
        return result
    }

    /// Libère la mémoire après 10 minutes sans dictée.
    private func scheduleUnload() {
        idleTimer?.cancel()
        idleTimer = Task {
            try? await Task.sleep(for: Self.idleDelay)
            if !Task.isCancelled { unload() }
        }
    }

    private static func load(
        _ choice: ModelChoice,
        _ onProgress: @escaping @MainActor @Sendable (Double) -> Void,
        _ onDownloaded: @escaping @MainActor @Sendable () -> Void
    ) async throws -> Loaded {
        let cache = HubCache(cacheDirectory: AppFolder.models)
        guard let repo = Repo.ID(rawValue: choice.repo) else {
            throw STTModelError.invalidRepositoryID(choice.repo)
        }
        let folder = try await ModelUtils.resolveOrDownloadModel(
            client: HubClient(cache: cache), cache: cache, repoID: repo,
            requiredExtension: "safetensors",
            progressHandler: { onProgress($0.fractionCompleted) })
        try Task.checkCancellation()
        await onDownloaded()

        let silence = MLXArray.zeros([16_000])
        // Le premier calcul compile les noyaux Metal : on le paie ici plutôt qu'à la première dictée.
        switch choice {
        case .nano:
            let model = try await CohereTranscribe2Model.fromModelDirectory(folder)
            _ = try model.generate(
                audio: silence, generationParameters: STTGenerateParameters(maxTokens: 8, language: "fr"),
                options: CohereTranscribe2Options(transcriptMode: .clean))
            return Loaded(choice, model)
        case .whisper:
            let model = try await WhisperModel.fromDirectory(folder, cache: cache)
            _ = model.generate(audio: silence, generationParameters: STTGenerateParameters(maxTokens: 8, language: "fr"))
            return Loaded(choice, model)
        }
    }
}
