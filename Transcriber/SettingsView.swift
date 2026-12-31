import SwiftUI

// MARK: - Model row (shared by Ajustes and the first-launch screen)

struct ModelOptionRow: View {
    let name: String
    let badge: String
    let size: String
    let detail: String
    let isSelected: Bool
    let isDownloaded: Bool
    let isRecommended: Bool
    let job: ModelStore.Job?
    let onSelect: () -> Void
    let onDownload: (() -> Void)?
    let onDelete: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button(action: onSelect) {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.title2)
                        .foregroundStyle(isSelected ? Color.accentColor : .secondary)

                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 8) {
                            Text(name).font(.headline)
                            Text(badge)
                                .font(.caption.bold())
                                .padding(.horizontal, 8).padding(.vertical, 2)
                                .background(Color.accentColor.opacity(0.15), in: Capsule())
                                .foregroundStyle(Color.accentColor)
                        }
                        Text(detail)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        HStack(spacing: 6) {
                            Text(size)
                            if isRecommended { Text("· Recomendado") }
                            if isDownloaded {
                                Label("Descargado", systemImage: "checkmark.icloud")
                                    .foregroundStyle(.green)
                            }
                        }
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            jobView
                .padding(.leading, 40)
        }
        .padding(.vertical, 6)
    }

    @ViewBuilder
    private var jobView: some View {
        switch job {
        case .downloading(let p):
            VStack(alignment: .leading, spacing: 4) {
                ProgressView(value: p)
                Text("Descargando… \(Int(p * 100)) %")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        case .preparing:
            HStack(spacing: 8) {
                ProgressView()
                Text("Preparando el modelo en tu iPhone…")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        case .failed(let message):
            VStack(alignment: .leading, spacing: 6) {
                Text("Error: \(message)")
                    .font(.footnote).foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
                if let onDownload { Button("Reintentar", action: onDownload).font(.footnote.bold()) }
            }
        case nil:
            HStack(spacing: 16) {
                if !isDownloaded, let onDownload {
                    Button(action: onDownload) {
                        Label("Descargar", systemImage: "arrow.down.circle")
                    }
                    .font(.subheadline.bold())
                }
                if isDownloaded, !isSelected, let onDelete {
                    Button(role: .destructive, action: onDelete) {
                        Label("Borrar", systemImage: "trash")
                    }
                    .font(.subheadline)
                }
            }
            .buttonStyle(.borderless)
        }
    }
}

// MARK: - Ajustes

struct SettingsView: View {
    @Environment(ModelStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @AppStorage(TranscriptionPipeline.heatWarningKey) private var heatWarning = true

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(TranscriptionModel.allCases) { m in
                        ModelOptionRow(
                            name: m.name, badge: m.badge, size: m.sizeText, detail: m.detail,
                            isSelected: store.selectedTranscription == m,
                            isDownloaded: store.isDownloaded(m),
                            isRecommended: m == .recommended,
                            job: store.job(m.id),
                            onSelect: { select(m) },
                            onDownload: { Task { await store.download(m) } },
                            onDelete: { store.delete(m) }
                        )
                    }
                } header: {
                    Text("Transcripción")
                } footer: {
                    Text("Convierte el audio en texto. Si un modelo no está descargado, se descarga al elegirlo. Mantén la app abierta durante la descarga.")
                }

                Section {
                    ForEach(SummaryModel.allCases) { m in
                        ModelOptionRow(
                            name: m.name, badge: m.badge, size: m.sizeText, detail: m.detail,
                            isSelected: store.selectedSummary == m,
                            isDownloaded: store.isDownloaded(m),
                            isRecommended: m == .recommended,
                            job: store.job(m.id),
                            onSelect: { select(m) },
                            onDownload: { Task { await store.download(m) } },
                            onDelete: { store.delete(m) }
                        )
                    }
                } header: {
                    Text("Resumen y chat con IA")
                } footer: {
                    Text("Todos los modelos son gratuitos y funcionan sin internet. Los audios nunca salen de tu iPhone.")
                }

                Section {
                    Toggle("Avisar si el iPhone está caliente", isOn: $heatWarning)
                } header: {
                    Text("Avisos")
                } footer: {
                    Text("Si está activado y el iPhone está caliente, la app espera a que se enfríe antes de procesar el audio, o puedes elegir ignorar el aviso.")
                }
            }
            .navigationTitle("Ajustes")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Listo") { dismiss() }
                }
            }
        }
    }

    private func select(_ m: TranscriptionModel) {
        store.selectedTranscription = m
        if !store.isDownloaded(m) { Task { await store.download(m) } }
    }

    private func select(_ m: SummaryModel) {
        store.selectedSummary = m
        if !store.isDownloaded(m) { Task { await store.download(m) } }
    }
}
