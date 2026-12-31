import SwiftUI

struct TranscriptDetailView: View {

    let transcript: AudioTranscript

    @State private var showingFullTranscript = false
    @State private var copied = false
    @State private var generating = false
    @Environment(\.modelContext) private var modelContext

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {

                metadataHeader

                Divider()

                sectionCard(title: "Resumen", systemImage: "text.quote") {
                    if transcript.summary.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Este audio aún no tiene resumen.")
                                .foregroundStyle(.secondary)
                            Button {
                                Task { await generateSummary() }
                            } label: {
                                if generating {
                                    HStack(spacing: 8) { ProgressView(); Text("Generando resumen…") }
                                } else {
                                    Label("Generar resumen", systemImage: "sparkles")
                                }
                            }
                            .buttonStyle(.borderedProminent)
                            .disabled(generating)
                        }
                    } else {
                        Text(transcript.summary)
                            .font(.body)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                NavigationLink(value: Route.chat(transcript)) {
                    Label("Preguntar a la IA sobre este audio", systemImage: "bubble.left.and.text.bubble.right")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.bordered)
                .disabled(generating) // one AI task at a time

                if !transcript.keywords.isEmpty {
                    sectionCard(title: "Palabras clave", systemImage: "tag") {
                        FlowLayout(spacing: 8) {
                            ForEach(transcript.keywords, id: \.self) { keyword in
                                Text(keyword)
                                    .font(.subheadline)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(.blue.opacity(0.1), in: Capsule())
                                    .foregroundStyle(.blue)
                            }
                        }
                    }
                }

                sectionCard(title: "Transcripción completa", systemImage: "doc.text") {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(transcript.rawTranscript)
                            .font(.body)
                            .lineLimit(showingFullTranscript ? nil : 5)
                            .fixedSize(horizontal: false, vertical: true)

                        Button(showingFullTranscript ? "Ver menos" : "Ver todo") {
                            withAnimation(.easeInOut) {
                                showingFullTranscript.toggle()
                            }
                        }
                        .font(.subheadline.bold())
                        .foregroundStyle(.blue)
                    }
                }
            }
            .padding()
        }
        .navigationTitle("Transcripción")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                ShareLink(
                    item: shareText,
                    subject: Text("Transcripción de mensaje de voz")
                ) {
                    Image(systemName: "square.and.arrow.up")
                }
            }
        }
    }

    private func generateSummary() async {
        generating = true
        defer { generating = false }
        let text = transcript.rawTranscript
        let summary: String
        await ChatEngine.shared.unload()
        do {
            summary = try await LLMSummaryEngine().summarize(text, language: transcript.language, model: ModelSelection.summary)
        } catch {
            summary = SummaryEngine().summarize(text)
        }
        transcript.summary = summary
        try? modelContext.save()
    }

    // MARK: - Metadata Header

    private var metadataHeader: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(transcript.dateCreated.formatted(.dateTime.day().month(.wide).year().hour().minute().locale(Locale(identifier: "es_ES"))))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Label(transcript.formattedDuration, systemImage: "waveform")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer()

            // Copy raw transcript to clipboard
            Button {
                UIPasteboard.general.string = transcript.rawTranscript
                withAnimation { copied = true }
                Task {
                    try? await Task.sleep(for: .seconds(2))
                    withAnimation { copied = false }
                }
            } label: {
                Label(
                    copied ? "Copiado" : "Copiar",
                    systemImage: copied ? "checkmark" : "doc.on.doc"
                )
                .font(.subheadline)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
                .foregroundStyle(copied ? .green : .primary)
            }
            .animation(.easeInOut, value: copied)
        }
    }

    // MARK: - Section Card

    @ViewBuilder
    private func sectionCard<Content: View>(
        title: String,
        systemImage: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(title, systemImage: systemImage)
                .font(.headline)
            content()
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
    }

    // MARK: - Share Text

    private var shareText: String {
        """
        📋 Resumen:
        \(transcript.summary)

        📝 Transcripción completa:
        \(transcript.rawTranscript)

        🏷️ Palabras clave: \(transcript.keywords.joined(separator: ", "))

        — Transcrito el \(transcript.dateCreated.formatted(.dateTime.day().month(.wide).year().hour().minute().locale(Locale(identifier: "es_ES"))))
        """
    }
}

// MARK: - Flow Layout (wrapping chip rows)

struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) -> CGSize {
        let maxWidth = proposal.width ?? 0
        var totalHeight: CGFloat = 0
        var rowWidth: CGFloat = 0
        var rowHeight: CGFloat = 0

        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if rowWidth + size.width > maxWidth, rowWidth > 0 {
                totalHeight += rowHeight + spacing
                rowWidth = 0
                rowHeight = 0
            }
            rowWidth += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        totalHeight += rowHeight
        return CGSize(width: maxWidth, height: totalHeight)
    }

    func placeSubviews(
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0

        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x + size.width > bounds.maxX, x > bounds.minX {
                y += rowHeight + spacing
                x = bounds.minX
                rowHeight = 0
            }
            view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

// MARK: - Preview

#Preview {
    let transcript = AudioTranscript(
        audioFileName: "sample.m4a",
        audioDurationSeconds: 92,
        rawTranscript: "Hola, buenas tardes. Te llamo para decirte que la reunión del lunes se canceló. Nos vemos el miércoles mejor, a las tres de la tarde en la oficina de siempre. Avísame si te va bien. Ah, y trae los documentos del contrato que necesitamos revisarlos.",
        summary: "La reunión del lunes fue cancelada. Se propone reunirse el miércoles a las 3pm en la oficina habitual.",
        keywords: ["reunión", "lunes", "miércoles", "oficina", "contrato", "documentos"],
        language: "es"
    )
    NavigationStack {
        TranscriptDetailView(transcript: transcript)
    }
}
