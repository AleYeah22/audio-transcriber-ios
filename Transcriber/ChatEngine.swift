import Foundation
import HuggingFace
import MLX
import MLXHuggingFace
import MLXLLM
import MLXLMCommon
import Tokenizers

/// One message of a chat with the local AI.
nonisolated struct ChatMessage: Identifiable, Codable, Equatable, Sendable {
    enum Role: String, Codable, Sendable { case user, assistant }
    var id = UUID()
    var role: Role
    var text: String
}

/// Multi-turn chat using the same local LLM as the summaries (no extra download).
/// The model stays loaded while a chat is open, and must be unloaded before
/// Whisper or the summarizer run: both don't fit in the iPhone's memory.
actor ChatEngine {

    static let shared = ChatEngine()

    /// Longest message the user can send.
    static let maxPromptChars = 4_000

    private var container: ModelContainer?
    private var loadedModel: SummaryModel?

    /// Kept between turns so earlier messages don't need to be processed again.
    private var session: ChatSession?
    /// Messages `session` already contains; if they don't match, it is rebuilt.
    private var sessionMessages: [ChatMessage] = []
    private var sessionInstructions = ""
    private var sessionChars = 0

    private var running: Task<Void, Error>?

    enum ChatError: LocalizedError {
        case notDownloaded
        case unavailable
        case interrupted
        var errorDescription: String? {
            switch self {
            case .notDownloaded: return "El modelo de IA elegido no está descargado. Descárgalo en Ajustes."
            case .unavailable: return "La IA local solo funciona en un iPhone real, no en el simulador."
            case .interrupted: return "La respuesta se detuvo porque saliste de la app."
            }
        }
    }

    // MARK: - Public API

    /// Answers the last message in `messages` (which must be from the user).
    /// `onText` receives the whole answer so far each time it grows.
    func reply(
        to messages: [ChatMessage],
        instructions: String,
        model: SummaryModel,
        onText: @escaping @MainActor @Sendable (String) -> Void
    ) async throws {
        running?.cancel()
        _ = await running?.result
        try Task.checkCancellation()

        let task = Task {
            try await self.generate(messages, instructions: instructions, model: model, onText: onText)
        }
        running = task
        try await withTaskCancellationHandler {
            try await task.value
        } onCancel: {
            task.cancel()
        }
    }

    /// Stops any answer in progress and frees the model's memory.
    func unload() async {
        running?.cancel()
        _ = await running?.result
        running = nil
        guard container != nil else { return }
        dropSession()
        container = nil
        loadedModel = nil
        #if !targetEnvironment(simulator)
        Memory.clearCache()
        #endif
    }

    // MARK: - Generation

    private func generate(
        _ messages: [ChatMessage],
        instructions: String,
        model: SummaryModel,
        onText: @MainActor @Sendable (String) -> Void
    ) async throws {
        #if targetEnvironment(simulator)
        throw ChatError.unavailable
        #else
        guard let prompt = messages.last, prompt.role == .user else { return }
        guard LLMSummaryEngine.isDownloaded(model) else { throw ChatError.notDownloaded }
        guard !AppLifecycle.leftApp.isSet else { throw ChatError.interrupted }

        let container = try await loadContainer(model)
        try Task.checkCancellation()

        let session = prepareSession(
            container, history: Array(messages.dropLast()), prompt: prompt, instructions: instructions, model: model)

        var answer = ""
        do {
            for try await piece in session.streamResponse(to: prompt.text) {
                // The GPU can't be used in the background: stop as soon as the user leaves.
                if AppLifecycle.leftApp.isSet { throw ChatError.interrupted }
                try Task.checkCancellation()
                answer += piece
                await onText(Self.visibleText(answer))
            }
            try Task.checkCancellation()
        } catch {
            // Wait for the GPU to finish, then rebuild from the visible messages next time.
            await session.synchronize()
            dropSession()
            throw error
        }

        sessionMessages = messages + [ChatMessage(role: .assistant, text: Self.visibleText(answer))]
        sessionChars += prompt.text.count + answer.count
        #endif
    }

    private func loadContainer(_ model: SummaryModel) async throws -> ModelContainer {
        if let container, loadedModel == model { return container }
        dropSession()
        container = nil
        Memory.clearCache()
        Memory.cacheLimit = 64 * 1024 * 1024
        let new = try await #huggingFaceLoadModelContainer(
            configuration: LLMSummaryEngine.configuration(model),
            progressHandler: { _ in }
        )
        container = new
        loadedModel = model
        return new
    }

    /// Reuses the current session if it matches the conversation and still has room;
    /// otherwise starts a new one with the most recent messages.
    private func prepareSession(
        _ container: ModelContainer,
        history: [ChatMessage],
        prompt: ChatMessage,
        instructions: String,
        model: SummaryModel
    ) -> ChatSession {
        let limit = Self.contextChars(model)
        let matches = sessionInstructions == instructions
            && sessionMessages.map(\.role) == history.map(\.role)
            && sessionMessages.map(\.text) == history.map(\.text)
        if let session, matches, sessionChars + prompt.text.count <= limit { return session }

        dropSession()
        let recent = Self.recent(history, maxChars: max(limit - instructions.count - prompt.text.count, 0) / 2)
        let new = ChatSession(
            container,
            instructions: instructions,
            history: recent.map { $0.role == .user ? .user($0.text) : .assistant($0.text) },
            generateParameters: GenerateParameters(
                maxTokens: 700,
                temperature: 0.6,
                topP: 0.9,
                repetitionPenalty: 1.05
            ),
            additionalContext: ["enable_thinking": false]
        )
        session = new
        sessionInstructions = instructions
        sessionChars = instructions.count + recent.reduce(0) { $0 + $1.text.count }
        return new
    }

    private func dropSession() {
        session = nil
        sessionMessages = []
        sessionInstructions = ""
        sessionChars = 0
    }

    // MARK: - Helpers

    /// How much text the AI keeps in mind. More text uses more RAM, so the largest model gets less.
    private static func contextChars(_ model: SummaryModel) -> Int {
        model == .qwen3_4b ? 8_000 : 12_000
    }

    /// The latest messages that fit, starting with one from the user.
    private static func recent(_ messages: [ChatMessage], maxChars: Int) -> [ChatMessage] {
        var used = 0
        var result: [ChatMessage] = []
        for message in messages.reversed() {
            used += message.text.count
            if used > maxChars { break }
            result.insert(message, at: 0)
        }
        return Array(result.drop { $0.role == .assistant })
    }

    /// Hides any <think>…</think> block.
    private static func visibleText(_ output: String) -> String {
        var text = output
        if let start = text.range(of: "<think>") {
            let end = text.range(of: "</think>", range: start.upperBound..<text.endIndex)
            text.removeSubrange(start.lowerBound..<(end?.upperBound ?? text.endIndex))
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
