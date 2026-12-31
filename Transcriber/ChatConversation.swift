import Foundation

/// State of one chat: the general one, or the one about a specific audio.
/// Messages are saved on the device as JSON and never sent anywhere.
@MainActor
@Observable
final class ChatConversation {

    /// Audio text included in the AI's instructions. Longer audios are cut (the summary is still included).
    nonisolated static let maxTranscriptChars = 5_000

    private(set) var messages: [ChatMessage] = []
    private(set) var isGenerating = false
    /// Answer being written; empty while the model loads.
    private(set) var partialAnswer = ""
    var errorMessage: String?
    var input = ""

    let isAboutAudio: Bool
    let transcriptWasCut: Bool
    private let instructions: String
    private let fileURL: URL
    private var task: Task<Void, Never>?

    init(transcript: AudioTranscript?) {
        isAboutAudio = transcript != nil
        transcriptWasCut = (transcript?.rawTranscript.count ?? 0) > Self.maxTranscriptChars
        instructions = Self.instructions(for: transcript)
        fileURL = Self.fileURL(for: transcript?.id)
        if let data = try? Data(contentsOf: fileURL),
           let saved = try? JSONDecoder().decode([ChatMessage].self, from: data) {
            messages = saved
        }
    }

    var canSend: Bool {
        !isGenerating && !inputIsTooLong && !trimmedInput.isEmpty
    }
    var inputIsTooLong: Bool { trimmedInput.count > ChatEngine.maxPromptChars }
    private var trimmedInput: String { input.trimmingCharacters(in: .whitespacesAndNewlines) }

    // MARK: - Actions

    func send() {
        guard canSend else { return }
        let question = ChatMessage(role: .user, text: trimmedInput)
        input = ""
        errorMessage = nil
        partialAnswer = ""
        messages.append(question)
        isGenerating = true

        let history = messages
        task = Task {
            var failure: Error?
            do {
                try await ChatEngine.shared.reply(
                    to: history, instructions: instructions, model: ModelSelection.summary
                ) { [weak self] text in
                    self?.partialAnswer = text
                }
            } catch {
                failure = error
            }
            finish(question: question, failure: failure)
        }
    }

    func stop() { task?.cancel() }

    func clear() {
        guard !isGenerating else { return }
        messages = []
        errorMessage = nil
        save()
    }

    private func finish(question: ChatMessage, failure: Error?) {
        if partialAnswer.isEmpty {
            // No answer: give the question back so it can be sent again.
            messages.removeAll { $0.id == question.id }
            if input.isEmpty { input = question.text }
        } else {
            messages.append(ChatMessage(role: .assistant, text: partialAnswer))
        }
        if let failure, !(failure is CancellationError) {
            errorMessage = failure.localizedDescription
        } else if failure == nil, partialAnswer.isEmpty {
            errorMessage = "La IA no devolvió ninguna respuesta. Inténtalo de nuevo."
        }
        partialAnswer = ""
        isGenerating = false
        save()
    }

    // MARK: - Storage

    private static func fileURL(for transcriptID: UUID?) -> URL {
        let folder = URL.applicationSupportDirectory.appending(path: "Chats", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appending(path: (transcriptID?.uuidString ?? "general") + ".json")
    }

    private func save() {
        if messages.isEmpty {
            try? FileManager.default.removeItem(at: fileURL)
        } else if let data = try? JSONEncoder().encode(messages) {
            try? data.write(to: fileURL, options: .atomic)
        }
    }

    /// Removes the chat about an audio when the audio is deleted.
    static func deleteSaved(for transcriptID: UUID) {
        try? FileManager.default.removeItem(at: fileURL(for: transcriptID))
    }

    // MARK: - Instructions

    private static func instructions(for transcript: AudioTranscript?) -> String {
        let base = """
        Eres un asistente útil que funciona dentro del iPhone del usuario, sin internet. \
        Responde en el idioma en el que te escriban, de forma clara y breve. \
        Si no sabes algo o no estás seguro, dilo: nunca inventes datos.
        """
        guard let transcript else { return base }
        let text = transcript.rawTranscript.prefix(maxTranscriptChars)
        let summary = transcript.summary.isEmpty
            ? "" : "\n\nResumen del audio:\n\(transcript.summary.prefix(1_500))"
        let cutNote = transcript.rawTranscript.count > maxTranscriptChars
            ? " (solo el principio, el audio es más largo)" : ""
        return """
        \(base)

        El usuario ha recibido un audio y te hará preguntas sobre él. Quien habla en el audio \
        es otra persona, no el usuario. Básate solo en el audio; si la respuesta no está ahí, \
        dilo. Si te pide una contestación, escríbela lista para enviar.\(summary)

        Transcripción\(cutNote), puede tener errores de reconocimiento de voz:
        \"\"\"\(text)\"\"\"
        """
    }
}
