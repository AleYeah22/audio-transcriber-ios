import SwiftUI

/// First-launch screen: explains the app, lets the user pick the models
/// and downloads them once. Everything works offline afterwards.
struct ModelDownloadView: View {

    @Environment(ModelStore.self) private var store

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                header
                features
                modelPicker
                downloadButton
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 24)
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    // MARK: - Sections

    private var header: some View {
        VStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(Color.accentColor.opacity(0.12))
                    .frame(width: 104, height: 104)
                Image(systemName: "waveform.and.mic")
                    .font(.system(size: 48))
                    .foregroundStyle(Color.accentColor)
                    .symbolEffect(.pulse, isActive: store.isBusy)
            }
            Text("Audio Transcriber")
                .font(.largeTitle.bold())
            Text("Transcribe y resume tus audios directamente en tu iPhone, sin internet y sin enviar nada a ningún servidor. Funciona con cualquier app, pero está pensada especialmente para WhatsApp.")
                .font(.body)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var features: some View {
        VStack(alignment: .leading, spacing: 14) {
            featureRow(icon: "lock.shield.fill", color: .green, text: "Tus audios nunca salen del móvil")
            featureRow(icon: "wifi.slash", color: .blue, text: "Funciona sin internet")
            featureRow(icon: "message.fill", color: .green, text: "Hecha para los audios de WhatsApp, compatible con cualquier app")
            featureRow(icon: "globe", color: .orange, text: "Entiende español e inglés, nombres y jerga")
            featureRow(icon: "gift.fill", color: .purple, text: "Modelos de IA gratuitos y de código abierto")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20))
    }

    private var modelPicker: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Elige los modelos")
                .font(.title3.bold())
            Text("Se descargan una sola vez. Puedes cambiarlos cuando quieras en Ajustes.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Text("TRANSCRIPCIÓN")
                .font(.footnote.bold()).foregroundStyle(.secondary)
            ForEach(TranscriptionModel.allCases) { m in
                ModelOptionRow(
                    name: m.name, badge: m.badge, size: m.sizeText, detail: m.detail,
                    isSelected: store.selectedTranscription == m,
                    isDownloaded: store.isDownloaded(m),
                    isRecommended: m == .recommended,
                    job: store.job(m.id),
                    onSelect: { if !store.isBusy { store.selectedTranscription = m } },
                    onDownload: nil, onDelete: nil
                )
            }

            Divider()

            Text("RESUMEN Y CHAT CON IA")
                .font(.footnote.bold()).foregroundStyle(.secondary)
            ForEach(SummaryModel.allCases) { m in
                ModelOptionRow(
                    name: m.name, badge: m.badge, size: m.sizeText, detail: m.detail,
                    isSelected: store.selectedSummary == m,
                    isDownloaded: store.isDownloaded(m),
                    isRecommended: m == .recommended,
                    job: store.job(m.id),
                    onSelect: { if !store.isBusy { store.selectedSummary = m } },
                    onDownload: nil, onDelete: nil
                )
            }
        }
        .padding(18)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20))
    }

    private var downloadButton: some View {
        VStack(spacing: 10) {
            Button {
                Task { await store.downloadSelected() }
            } label: {
                Label(store.isBusy ? "Descargando…" : "Descargar y empezar",
                      systemImage: "arrow.down.circle.fill")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(store.isBusy)

            Label("Te recomendamos usar Wi-Fi y mantener la app abierta hasta que termine la descarga.", systemImage: "wifi")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func featureRow(icon: String, color: Color, text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 14) {
            Image(systemName: icon)
                .foregroundStyle(color)
                .frame(width: 26)
            Text(text)
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

#Preview {
    ModelDownloadView()
        .environment(ModelStore())
}
