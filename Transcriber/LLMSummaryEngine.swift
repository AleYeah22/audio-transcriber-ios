import Foundation
import HuggingFace
import MLX
import MLXHuggingFace
import MLXLLM
import MLXLMCommon
import Tokenizers

/// On-device summarizer using a small open LLM running on MLX (iPhone GPU).
/// Free, private, works offline after the one-time download.
/// The model is loaded only for the summary and released right after to keep RAM and heat low.
actor LLMSummaryEngine {

    static func configuration(_ model: SummaryModel) -> ModelConfiguration {
        ModelConfiguration(id: model.rawValue, extraEOSTokens: model.eosTokens)
    }

    // MARK: - Download / storage

    private static func readyKey(_ model: SummaryModel) -> String { "llmReady." + model.rawValue }

    /// Hugging Face cache folder for a model, e.g. models--mlx-community--Qwen3-1.7B-4bit
    private static func cacheFolder(_ model: SummaryModel) -> URL {
        AppConstants.huggingFaceCacheURL.appending(
            path: "models--" + model.rawValue.replacingOccurrences(of: "/", with: "--"),
            directoryHint: .isDirectory
        )
    }

    static func isDownloaded(_ model: SummaryModel) -> Bool {
        #if targetEnvironment(simulator)
        return UserDefaults.standard.bool(forKey: readyKey(model))
        #else
        let flagged = UserDefaults.standard.bool(forKey: readyKey(model))
            || (model == .qwen3_1_7b && UserDefaults.standard.bool(forKey: AppConstants.llmReadyKey))
        return flagged && FileManager.default.fileExists(atPath: cacheFolder(model).path)
        #endif
    }

    /// Downloads the model files only (no GPU work, so it can continue in the background).
    /// The model is loaded the first time a summary is made. Progress 0.0–1.0.
    static func downloadModel(_ model: SummaryModel, progress: @escaping @Sendable (Double) -> Void) async throws {
        #if targetEnvironment(simulator)
        progress(1) // MLX needs a real GPU; the simulator has none.
        UserDefaults.standard.set(true, forKey: readyKey(model))
        return
        #else
        let downloader = #hubDownloader()
        _ = try await downloader.download(
            id: model.rawValue,
            revision: nil,
            matching: ["*.safetensors", "*.json", "*.jinja"],
            useLatest: false,
            progressHandler: { p in progress(p.fractionCompleted) }
        )
        UserDefaults.standard.set(true, forKey: readyKey(model))
        #endif
    }

    static func deleteModel(_ model: SummaryModel) {
        try? FileManager.default.removeItem(at: cacheFolder(model))
        UserDefaults.standard.removeObject(forKey: readyKey(model))
        if model == .qwen3_1_7b { UserDefaults.standard.removeObject(forKey: AppConstants.llmReadyKey) }
    }

    // MARK: - Summarize

    /// Summarizes a transcript. Short audios get one bullet; long ones get as many
    /// bullets as topics (long transcripts are summarized in parts).
    /// Throws `SummaryError.interrupted` if the app leaves the screen (GPU not allowed in background).
    func summarize(
        _ transcript: String,
        language: String,
        model: SummaryModel,
        onProgress: @escaping @Sendable (Double) -> Void = { _ in }
    ) async throws -> String {
        #if targetEnvironment(simulator)
        throw SummaryError.empty // simulator: use the simple fallback summary
        #else
        guard await MainActor.run(body: { AppLifecycle.isActive }) else { throw SummaryError.interrupted }

        // Keep GPU buffer cache small: we load once, generate, then release.
        Memory.cacheLimit = 64 * 1024 * 1024
        defer { Memory.clearCache() }

        let container = try await #huggingFaceLoadModelContainer(
            configuration: Self.configuration(model),
            progressHandler: { _ in }
        )

        let chunks = Self.split(transcript, maxChars: 6_000)
        var points: [String] = []
        var todos: [String] = []

        for (index, chunk) in chunks.enumerated() {
            let words = chunk.split(whereSeparator: \.isWhitespace).count
            let length = Self.lengthGuide(words: words)

            let session = ChatSession(
                container,
                instructions: Self.instructions(language: language),
                generateParameters: GenerateParameters(
                    maxTokens: length.maxTokens,
                    temperature: 0.2,
                    topP: 0.9,
                    repetitionPenalty: 1.1
                ),
                // Qwen: answer directly instead of "thinking" first (faster, cooler).
                additionalContext: ["enable_thinking": false]
            )

            var raw = ""
            var generated = 0
            let prompt = Self.prompt(for: chunk, guide: length.instruction, part: chunks.count > 1 ? (index + 1, chunks.count) : nil)
            for try await piece in session.streamResponse(to: prompt) {
                raw += piece
                generated += 1
                // Stop GPU work right away if the user leaves the app.
                if generated % 4 == 0, await !MainActor.run(body: { AppLifecycle.isActive }) {
                    throw SummaryError.interrupted
                }
                let within = min(Double(generated) / Double(length.maxTokens), 1)
                onProgress((Double(index) + within) / Double(chunks.count))
            }

            let parsed = Self.parse(raw)
            for p in parsed.points where !points.contains(p) { points.append(p) }
            for t in parsed.todos where !todos.contains(t) { todos.append(t) }
        }

        let result = (points + todos.map { "Pendiente: " + $0 }).map { "• " + $0 }.joined(separator: "\n")
        guard !result.isEmpty else { throw SummaryError.empty }
        return result
        #endif
    }

    // MARK: - Prompting

    private struct LengthGuide {
        let instruction: String
        let maxTokens: Int
    }

    /// How long the summary should be, based on how much was said.
    private static func lengthGuide(words: Int) -> LengthGuide {
        switch words {
        case ..<60:
            return LengthGuide(
                instruction: "El audio es muy corto: resúmelo en UNA sola viñeta de una frase. Si me pide algo, inclúyelo en esa misma frase y no añadas \"Pendiente\".",
                maxTokens: 90)
        case ..<180:
            return LengthGuide(
                instruction: "Resúmelo en 1 o 2 viñetas cortas.",
                maxTokens: 160)
        case ..<450:
            return LengthGuide(
                instruction: "Resúmelo en 2 a 4 viñetas cortas, una por tema.",
                maxTokens: 280)
        default:
            return LengthGuide(
                instruction: "Es un audio largo: escribe una viñeta por cada tema distinto que se trate, tantas como hagan falta para no dejar ningún tema fuera, sin repetir ideas.",
                maxTokens: 520)
        }
    }

    private static func instructions(language: String) -> String {
        if language == "en" {
            return """
            You summarize voice messages that someone sent me (usually from WhatsApp). \
            The person speaking is the sender, not me. Write in Spanish, in the third \
            person ("Cuenta que…", "Pide que…", "Dice que…"). Be faithful: never invent \
            facts, never add advice or opinions. Keep names, places, dates, times and \
            slang exactly as said. Output only the bullet points.
            """
        }
        return """
        Resumes mensajes de voz que alguien me ha enviado (normalmente por WhatsApp). \
        Quien habla es la persona que envía el audio, no yo. Escribe en español, en \
        tercera persona ("Cuenta que…", "Pide que…", "Dice que…"). Sé fiel: nunca \
        inventes datos ni añadas consejos u opiniones. Respeta nombres de personas, \
        lugares, fechas, horas y la jerga tal como se dicen. Devuelve solo las viñetas.
        """
    }

    private static func prompt(for text: String, guide: String, part: (Int, Int)?) -> String {
        let partNote = part.map { "Esta es la parte \($0.0) de \($0.1) de un audio largo; resume solo esta parte.\n" } ?? ""
        return """
        \(partNote)\(guide) Cada viñeta en su propia línea, empezando por "• ". \
        Solo si el mensaje me pide hacer algo concreto o propone un plan (quién, cuándo, \
        dónde), añade al final una viñeta "• Pendiente: …". Si no hay nada pendiente, no la pongas.

        Transcripción (puede tener errores de reconocimiento de voz):
        \"\"\"\(text)\"\"\"
        """
    }

    /// Splits long transcripts into parts at sentence boundaries.
    private static func split(_ text: String, maxChars: Int) -> [String] {
        guard text.count > maxChars else { return [text] }
        var parts: [String] = []
        var current = ""
        text.enumerateSubstrings(in: text.startIndex..<text.endIndex, options: .bySentences) { sentence, _, _, _ in
            guard let sentence else { return }
            if current.count + sentence.count > maxChars, !current.isEmpty {
                parts.append(current)
                current = ""
            }
            current += sentence
        }
        if !current.isEmpty { parts.append(current) }
        return parts
    }

    /// Normalizes the model output into bullet points and "Pendiente" items.
    static func parse(_ output: String) -> (points: [String], todos: [String]) {
        var text = output
        // Strip any <think>…</think> block.
        if let start = text.range(of: "<think>") {
            if let end = text.range(of: "</think>", range: start.upperBound..<text.endIndex) {
                text.removeSubrange(start.lowerBound..<end.upperBound)
            } else {
                text.removeSubrange(start.lowerBound..<text.endIndex)
            }
        }
        text = text.replacingOccurrences(of: "</think>", with: "")

        // Split on newlines and on inline bullets ("• a • b").
        let pieces = text
            .replacingOccurrences(of: "•", with: "\n")
            .components(separatedBy: .newlines)

        var lines: [String] = []
        for piece in pieces {
            var line = piece.trimmingCharacters(in: .whitespaces)
            // Remove list markers: "-", "*", "1.", "1)", leftover dots.
            while let first = line.first, "-*·.".contains(first) {
                line.removeFirst()
                line = line.trimmingCharacters(in: .whitespaces)
            }
            if let r = line.range(of: #"^\d+[\.\)]\s*"#, options: .regularExpression) {
                line.removeSubrange(r)
            }
            line = line.replacingOccurrences(of: "**", with: "")
            guard line.count > 2 else { continue }
            if !lines.contains(line) { lines.append(line) }
        }

        let emptyTodo = ["nada", "ninguno", "ninguna", "no hay", "n/a", "none", "-"]
        var points: [String] = []
        var todos: [String] = []
        for line in lines {
            let lower = line.lowercased()
            if lower.hasPrefix("pendiente") {
                let value = line.drop(while: { $0 != ":" }).dropFirst()
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                let check = value.lowercased().trimmingCharacters(in: .punctuationCharacters)
                if !check.isEmpty, !emptyTodo.contains(where: { check.hasPrefix($0) }) {
                    todos.append(value)
                }
            } else {
                points.append(line)
            }
        }
        return (points, todos)
    }

    static func clean(_ output: String) -> String {
        let parsed = parse(output)
        return (parsed.points + parsed.todos.map { "Pendiente: " + $0 }).map { "• " + $0 }.joined(separator: "\n")
    }

    enum SummaryError: LocalizedError {
        case empty
        case interrupted
        var errorDescription: String? {
            switch self {
            case .empty: return "El modelo no devolvió ningún resumen."
            case .interrupted: return "El resumen se pausó porque saliste de la app."
            }
        }
    }
}
