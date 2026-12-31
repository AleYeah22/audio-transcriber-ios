import SwiftUI
import SwiftData
import UniformTypeIdentifiers

/// Screens that can be pushed from the list.
enum Route: Hashable {
    case transcript(AudioTranscript)
    /// nil = general chat; otherwise about that audio.
    case chat(AudioTranscript?)
    case memos
}

struct ContentView: View {

    @Binding var pendingAudioFileName: String?

    @Query(sort: \AudioTranscript.dateCreated, order: .reverse)
    private var transcripts: [AudioTranscript]

    @Environment(\.modelContext) private var modelContext
    @State private var showingProcessing = false
    @State private var showingSettings = false
    @State private var path: [Route] = []
    @State private var editMode: EditMode = .inactive
    @State private var showingImporter = false
    /// Audio whose processing was interrupted (user left the app) → offer "Reprocesar".
    @AppStorage("interruptedAudio") private var interruptedAudio = ""
    @State private var importError: String?
    @State private var pipeline: TranscriptionPipeline?

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if transcripts.isEmpty {
                    emptyState
                } else {
                    transcriptList
                }
            }
            .safeAreaInset(edge: .top) {
                if !interruptedAudio.isEmpty && !showingProcessing {
                    HStack(spacing: 12) {
                        Image(systemName: "pause.circle.fill")
                            .font(.title2)
                            .foregroundStyle(.orange)
                        Text("Un audio no se terminó de procesar porque saliste de la app.")
                            .font(.subheadline)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                        Button("Reprocesar") { startProcessing(filename: interruptedAudio) }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                    }
                    .padding(14)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
                    .padding(.horizontal)
                }
            }
            .navigationTitle("Audio Transcriber")
            .environment(\.editMode, $editMode)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        showingSettings = true
                    } label: {
                        Label("Ajustes", systemImage: "gearshape")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showingImporter = true
                    } label: {
                        Label("Importar audio", systemImage: "plus")
                    }
                }
                ToolbarItem(placement: .bottomBar) {
                    Button {
                        path.append(.chat(nil))
                    } label: {
                        // Not a Label: the bottom bar would show only its icon.
                        HStack(spacing: 8) {
                            Image(systemName: "bubble.left.and.text.bubble.right")
                            Text("Chat con la IA")
                        }
                        .padding(.horizontal, 6)
                    }
                }
                ToolbarSpacer(.flexible, placement: .bottomBar)
                ToolbarItem(placement: .bottomBar) {
                    Button {
                        path.append(.memos)
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "note.text")
                            Text("Memos")
                        }
                        .padding(.horizontal, 6)
                    }
                }
                if !transcripts.isEmpty {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button(editMode.isEditing ? "Listo" : "Editar") {
                            withAnimation { editMode = editMode.isEditing ? .inactive : .active }
                        }
                    }
                }
            }
            .navigationDestination(for: Route.self) { route in
                // The ids give each audio a fresh screen when one replaces another.
                switch route {
                case .transcript(let transcript): TranscriptDetailView(transcript: transcript).id(transcript.id)
                case .chat(let transcript): ChatView(transcript: transcript).id(transcript?.id)
                case .memos: MemosView()
                }
            }
            .sheet(isPresented: $showingSettings) {
                SettingsView()
            }
            .fileImporter(isPresented: $showingImporter, allowedContentTypes: [.audio, .mpeg4Movie, .movie]) { result in
                switch result {
                case .success(let url):
                    do {
                        startProcessing(filename: try AudioImporter.importAudio(from: url))
                    } catch {
                        importError = error.localizedDescription
                    }
                case .failure(let error):
                    importError = error.localizedDescription
                }
            }
            .alert("No se pudo abrir el audio", isPresented: .constant(importError != nil)) {
                Button("Aceptar") { importError = nil }
            } message: {
                Text(importError ?? "")
            }
        }
        // Fires when a voice note is shared to the app while it is open
        .onChange(of: pendingAudioFileName) { _, newValue in
            guard let filename = newValue else { return }
            pendingAudioFileName = nil
            startProcessing(filename: filename)
        }
        // Fires on first appear — catches files shared while the app was closed
        .onAppear {
            checkForPendingFile()
        }
        .sheet(isPresented: $showingProcessing) {
            if let pipeline {
                ProcessingView(pipeline: pipeline, onDismiss: {
                    showingProcessing = false
                }, onReprocess: {
                    if !interruptedAudio.isEmpty { startProcessing(filename: interruptedAudio) }
                })
            }
        }
    }

    // MARK: - Subviews

    private var emptyState: some View {
        ScrollView {
            VStack(spacing: 22) {
                Image(systemName: "waveform.and.mic")
                    .font(.system(size: 64))
                    .foregroundStyle(Color.accentColor)
                    .padding(.top, 30)
                Text("Aún no hay audios")
                    .font(.title2.bold())

                VStack(alignment: .leading, spacing: 14) {
                    Label("Desde WhatsApp", systemImage: "message.fill")
                        .font(.headline)
                        .foregroundStyle(.green)
                    step(1, "Mantén pulsado un audio y toca **Reenviar**.")
                    step(2, "Toca el icono de **Compartir** (abajo a la derecha).")
                    step(3, "Elige **Audio Transcriber**.")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(18)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20))

                VStack(alignment: .leading, spacing: 10) {
                    Label("Desde cualquier otra app", systemImage: "square.and.arrow.up")
                        .font(.headline)
                    Text("Funciona con cualquier audio: Notas de Voz, Telegram, Archivos, correos… Compártelo con **Audio Transcriber** o pulsa **+** para importarlo. Está pensada especialmente para los audios de WhatsApp.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Button {
                        showingImporter = true
                    } label: {
                        Label("Importar audio", systemImage: "plus.circle.fill")
                            .font(.subheadline.bold())
                    }
                    .buttonStyle(.bordered)
                    .padding(.top, 4)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(18)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20))
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 30)
        }
    }

    private func step(_ n: Int, _ text: LocalizedStringKey) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text("\(n)")
                .font(.subheadline.bold())
                .frame(width: 24, height: 24)
                .background(Color.accentColor.opacity(0.15), in: Circle())
                .foregroundStyle(Color.accentColor)
            Text(text)
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var transcriptList: some View {
        List {
            ForEach(transcripts) { transcript in
                NavigationLink(value: Route.transcript(transcript)) {
                    TranscriptRowView(transcript: transcript)
                }
            }
            .onDelete(perform: deleteTranscripts)
        }
        .listStyle(.insetGrouped)
    }

    // MARK: - Actions

    /// Catches a file that was opened before this view appeared (cold launch from WhatsApp).
    private func checkForPendingFile() {
        if let filename = pendingAudioFileName {
            pendingAudioFileName = nil
            startProcessing(filename: filename)
        }
    }

    private func startProcessing(filename: String) {
        let pipe = TranscriptionPipeline(modelContext: modelContext)
        pipeline = pipe
        showingProcessing = true
        interruptedAudio = ""
        Task {
            await pipe.process(audioFileName: filename)
            switch pipe.state {
            case .interrupted:
                interruptedAudio = filename
            case .done(let transcript) where pipeline === pipe:
                // Open the new transcript, replacing whatever was open behind the sheet.
                path = [.transcript(transcript)]
            default:
                break
            }
        }
    }

    private func deleteTranscripts(at offsets: IndexSet) {
        for index in offsets {
            let transcript = transcripts[index]
            try? FileManager.default.removeItem(at: transcript.audioFileURL)
            ChatConversation.deleteSaved(for: transcript.id)
            modelContext.delete(transcript)
        }
        try? modelContext.save()
    }
}

// MARK: - Transcript Row

struct TranscriptRowView: View {
    let transcript: AudioTranscript

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(transcript.dateCreated.formatted(.dateTime.day().month(.abbreviated).hour().minute().locale(Locale(identifier: "es_ES"))))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Label(transcript.formattedDuration, systemImage: "waveform")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Text(transcript.summary.isEmpty ? transcript.rawTranscript : transcript.summary)
                .font(.subheadline)
                .lineLimit(3)

            if !transcript.keywords.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(transcript.keywords.prefix(4), id: \.self) { keyword in
                            Text(keyword)
                                .font(.caption2)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(.blue.opacity(0.12), in: Capsule())
                                .foregroundStyle(.blue)
                        }
                    }
                }
            }
        }
        .padding(.vertical, 4)
    }
}

// MARK: - Previews

#Preview("Empty state") {
    ContentView(pendingAudioFileName: .constant(nil))
        .modelContainer(for: AudioTranscript.self, inMemory: true)
}

#Preview("With transcripts") {
    let container = try! ModelContainer(
        for: AudioTranscript.self,
        configurations: ModelConfiguration(isStoredInMemoryOnly: true)
    )
    let samples = [
        AudioTranscript(
            audioFileName: "sample1.m4a",
            audioDurationSeconds: 92,
            rawTranscript: "Hola, buenas tardes. Te llamo para decirte que la reunión del lunes se canceló. Nos vemos el miércoles mejor, a las tres de la tarde en la oficina de siempre.",
            summary: "La reunión del lunes fue cancelada y se propone el miércoles a las 3pm en la oficina.",
            keywords: ["reunión", "lunes", "miércoles", "oficina"],
            language: "es"
        ),
        AudioTranscript(
            audioFileName: "sample2.m4a",
            audioDurationSeconds: 34,
            rawTranscript: "Oye, ¿me puedes traer los documentos del contrato? Los necesito antes de las cinco porque tengo que enviárselos al cliente.",
            summary: "Solicita los documentos del contrato antes de las cinco para enviárselos al cliente.",
            keywords: ["documentos", "contrato", "cliente"],
            language: "es"
        )
    ]
    samples.forEach { container.mainContext.insert($0) }

    return ContentView(pendingAudioFileName: .constant(nil))
        .modelContainer(container)
}
