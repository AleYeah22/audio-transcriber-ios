import SwiftUI

/// Chat with the local AI, either general or about one audio.
struct ChatView: View {

    @State private var chat: ChatConversation
    @State private var confirmingClear = false
    @FocusState private var inputFocused: Bool
    @Environment(\.scenePhase) private var scenePhase

    init(transcript: AudioTranscript? = nil) {
        _chat = State(initialValue: ChatConversation(transcript: transcript))
    }

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 12) {
                if chat.messages.isEmpty { intro }
                if chat.transcriptWasCut {
                    Text("Este audio es muy largo: la IA solo ve el principio de la transcripción y el resumen.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                ForEach(chat.messages) { ChatBubble(role: $0.role, text: $0.text) }
                if chat.isGenerating {
                    if chat.partialAnswer.isEmpty {
                        HStack(spacing: 8) {
                            ProgressView()
                            Text("Pensando…").foregroundStyle(.secondary)
                            Spacer()
                        }
                    } else {
                        ChatBubble(role: .assistant, text: chat.partialAnswer)
                    }
                }
                if let error = chat.errorMessage {
                    Label(error, systemImage: "exclamationmark.triangle")
                        .font(.footnote)
                        .foregroundStyle(.red)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding()
        }
        .defaultScrollAnchor(chat.messages.isEmpty ? .top : .bottom)
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom) { inputBar }
        .navigationTitle(chat.isAboutAudio ? "Chat sobre el audio" : "Chat con la IA")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    confirmingClear = true
                } label: {
                    Label("Borrar conversación", systemImage: "trash")
                }
                .disabled(chat.messages.isEmpty || chat.isGenerating)
            }
        }
        .alert("¿Borrar esta conversación?", isPresented: $confirmingClear) {
            Button("Borrar", role: .destructive) { chat.clear() }
            Button("Cancelar", role: .cancel) {}
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { Task { await ChatEngine.shared.unload() } }
        }
        .onDisappear {
            chat.stop()
            Task { await ChatEngine.shared.unload() } // free the memory
        }
    }

    private var intro: some View {
        VStack(spacing: 14) {
            Image(systemName: "bubble.left.and.text.bubble.right")
                .font(.system(size: 48))
                .foregroundStyle(Color.accentColor)
            Text(chat.isAboutAudio ? "Pregunta lo que quieras sobre este audio" : "Pregunta lo que quieras")
                .font(.title3.bold())
                .multilineTextAlignment(.center)
            Text("La IA funciona en tu iPhone, sin internet. Puede equivocarse: comprueba los datos importantes.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            if chat.isAboutAudio {
                ForEach(["¿Qué me pide exactamente?", "Escríbeme una respuesta para este audio"], id: \.self) { idea in
                    Button(idea) {
                        chat.input = idea
                        chat.send()
                    }
                    .buttonStyle(.bordered)
                    .disabled(chat.isGenerating)
                }
            }
        }
        .padding(.vertical, 30)
    }

    private var inputBar: some View {
        VStack(alignment: .leading, spacing: 6) {
            if chat.inputIsTooLong {
                Text("El mensaje es demasiado largo (máximo \(ChatEngine.maxPromptChars) caracteres).")
                    .font(.footnote)
                    .foregroundStyle(.red)
            }
            HStack(alignment: .bottom, spacing: 10) {
                TextField("Escribe un mensaje", text: $chat.input, axis: .vertical)
                    .lineLimit(1...5)
                    .focused($inputFocused)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .background(.background.secondary, in: RoundedRectangle(cornerRadius: 20))
                Button {
                    if chat.isGenerating { chat.stop() } else { chat.send() }
                } label: {
                    Image(systemName: chat.isGenerating ? "stop.circle.fill" : "arrow.up.circle.fill")
                        .font(.system(size: 34))
                }
                .disabled(!chat.isGenerating && !chat.canSend)
                .accessibilityLabel(chat.isGenerating ? "Detener" : "Enviar")
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(.bar)
    }
}

// MARK: - Bubble

private struct ChatBubble: View {
    let role: ChatMessage.Role
    let text: String

    private var isUser: Bool { role == .user }

    var body: some View {
        Text(isUser ? AttributedString(text) : formatted)
            .textSelection(.enabled)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .foregroundStyle(isUser ? Color.white : Color.primary)
            .background(isUser ? Color.accentColor : Color.secondary.opacity(0.15),
                        in: RoundedRectangle(cornerRadius: 18))
            .frame(maxWidth: .infinity, alignment: isUser ? .trailing : .leading)
            .padding(isUser ? .leading : .trailing, 36)
    }

    /// Shows the AI's **bold** and similar formatting, keeping its line breaks.
    private var formatted: AttributedString {
        (try? AttributedString(
            markdown: text,
            options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        )) ?? AttributedString(text)
    }
}
