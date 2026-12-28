import Foundation
import HuggingFace
import MLX
import MLXAudioCore
import MLXLLM
import MLXLMCommon
import NaturalLanguage
import Tokenizers

/// Transforme la transcription d'une réunion en notes propres, avec un petit modèle de texte local.
/// Le modèle n'est en mémoire que pendant la rédaction.
actor Writer {
    static let shared = Writer()
    static let repo = "mlx-community/Qwen3.5-4B-4bit"
    /// Au-delà, la transcription est résumée en plusieurs parties, puis les parties sont réunies.
    private static let partLength = 40_000

    struct Notes: Sendable, Equatable {
        let title: String
        let body: String
    }

    struct Empty: LocalizedError {
        var errorDescription: String? { "No notes" }
    }

    private var downloading: Task<URL, Error>?

    /// Le premier téléchargement commence dès le début de la réunion.
    func download(onProgress: @escaping @MainActor @Sendable (Double) -> Void = { _ in }) async throws -> URL {
        if let downloading { return try await downloading.value }
        let task = Task {
            let cache = HubCache(cacheDirectory: AppFolder.models)
            guard let id = Repo.ID(rawValue: Self.repo) else { throw URLError(.badURL) }
            return try await ModelUtils.resolveOrDownloadModel(
                client: HubClient(cache: cache), cache: cache, repoID: id, requiredExtension: "safetensors",
                additionalMatchingPatterns: ["*.jinja"], progressHandler: { onProgress($0.fractionCompleted) })
        }
        downloading = task
        defer { downloading = nil }
        return try await task.value
    }

    func notes(for transcript: String) async throws -> Notes {
        let folder = try await download()
        defer { Memory.clearCache() }
        let model = try await LLMModelFactory.shared.loadContainer(from: folder, using: TokenizerFiles())
        let language = Self.language(of: transcript)
        var text = transcript
        let parts = Self.parts(of: transcript, length: Self.partLength)
        if parts.count > 1 {
            var summaries: [String] = []
            for part in parts { summaries.append(try await ask(model, Self.format(language), part)) }
            text = summaries.joined(separator: "\n\n")
        }
        let notes = Self.parse(try await ask(model, Self.format(language), text))
        guard !notes.body.isEmpty else { throw Empty() }
        return notes
    }

    private func ask(_ model: ModelContainer, _ instructions: String, _ text: String) async throws -> String {
        let session = ChatSession(
            model, instructions: instructions,
            generateParameters: GenerateParameters(maxTokens: 2_000, temperature: 0),
            additionalContext: ["enable_thinking": false])
        return try await session.respond(to: "Transcript:\n\n\(text)")
    }

    private static func format(_ language: String) -> String {
        """
        You turn the transcript of a meeting into clean, short notes. Write the notes in \(language), \
        but keep the two headings below in English.
        Only use what is said in the transcript. Never invent a name, a number, a date or a decision, \
        and never give someone a task that another person took.
        The transcript comes from speech recognition: fix obvious recognition mistakes and skip small talk.
        Answer with exactly this format and nothing else:

        # Title of the meeting, 2 to 6 words
        What the meeting was about and what came out of it, in 1 to 3 sentences.
        ## Key points
        - One short sentence per fact or decision, without the tasks
        ## Next steps
        - One task per line, with who does it and when if it was said

        If it is not clear who does a task, write only the task.
        If nobody agreed to do anything, stop after "Key points".
        """
    }

    static func language(of text: String) -> String {
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(String(text.prefix(5_000)))
        let code = recognizer.dominantLanguage?.rawValue ?? "en"
        return Locale(identifier: "en").localizedString(forLanguageCode: code) ?? "English"
    }

    /// Coupe entre deux paragraphes, jamais au milieu d'une phrase.
    static func parts(of text: String, length: Int) -> [String] {
        var parts: [String] = []
        for paragraph in text.components(separatedBy: "\n") {
            if let last = parts.last, last.count + paragraph.count < length {
                parts[parts.count - 1] = last + "\n" + paragraph
            } else {
                parts.append(paragraph)
            }
        }
        return parts
    }

    static func parse(_ answer: String) -> Notes {
        let text = answer.components(separatedBy: "</think>").last ?? answer
        var lines = text.trimmingCharacters(in: .whitespacesAndNewlines).components(separatedBy: "\n")
        var title = ""
        if let first = lines.first, first.hasPrefix("# ") {
            title = first.dropFirst(2).trimmingCharacters(in: CharacterSet(charactersIn: " *\"."))
            lines.removeFirst()
        }
        // « Next steps » suivi d'un seul mot, comme « Aucun » : la section ne sert à rien.
        if let last = lines.lastIndex(where: { $0.hasPrefix("## Next") }) {
            let items = lines[(last + 1)...].filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            if items.count <= 1, items.allSatisfy({ $0.split(separator: " ").count <= 2 }) { lines.removeSubrange(last...) }
        }
        let body = lines.joined(separator: "\n").replacingOccurrences(of: "**", with: "")
        return Notes(title: title, body: body.trimmingCharacters(in: .whitespacesAndNewlines))
    }
}

/// Relie le découpage en mots de Hugging Face à la bibliothèque des modèles de texte.
private struct TokenizerFiles: TokenizerLoader {
    func load(from directory: URL) async throws -> any MLXLMCommon.Tokenizer {
        Bridge(upstream: try await AutoTokenizer.from(modelFolder: directory))
    }

    private struct Bridge: MLXLMCommon.Tokenizer {
        let upstream: any Tokenizers.Tokenizer

        var bosToken: String? { upstream.bosToken }
        var eosToken: String? { upstream.eosToken }
        var unknownToken: String? { upstream.unknownToken }

        func encode(text: String, addSpecialTokens: Bool) -> [Int] {
            upstream.encode(text: text, addSpecialTokens: addSpecialTokens)
        }
        func decode(tokenIds: [Int], skipSpecialTokens: Bool) -> String {
            upstream.decode(tokens: tokenIds, skipSpecialTokens: skipSpecialTokens)
        }
        func convertTokenToId(_ token: String) -> Int? { upstream.convertTokenToId(token) }
        func convertIdToToken(_ id: Int) -> String? { upstream.convertIdToToken(id) }
        func applyChatTemplate(
            messages: [[String: any Sendable]], tools: [[String: any Sendable]]?, additionalContext: [String: any Sendable]?
        ) throws -> [Int] {
            try upstream.applyChatTemplate(messages: messages, tools: tools, additionalContext: additionalContext)
        }
    }
}
