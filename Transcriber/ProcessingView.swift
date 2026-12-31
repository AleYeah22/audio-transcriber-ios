import SwiftUI

/// Sheet shown while the transcription pipeline runs.
/// Automatically dismisses when done, or shows an error alert on failure.
struct ProcessingView: View {

    @Bindable var pipeline: TranscriptionPipeline
    let onDismiss: () -> Void
    var onReprocess: () -> Void = {}

    @State private var showingError = false
    @State private var errorMessage = ""

    var body: some View {
        VStack(spacing: 36) {
            Spacer()

            // Animated icon
            ZStack {
                Circle()
                    .fill(iconColor.opacity(0.1))
                    .frame(width: 110, height: 110)
                    .animation(.easeInOut, value: pipeline.state)

                Image(systemName: stateIcon)
                    .font(.system(size: 48))
                    .foregroundStyle(iconColor)
                    .symbolEffect(.pulse, isActive: isActive)
                    .contentTransition(.symbolEffect(.replace))
            }

            // Status text
            VStack(spacing: 8) {
                Text(stateTitle)
                    .font(.title3.bold())
                    .animation(.none, value: stateTitle)

                Text(stateSubtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)
            }

            // Progress indicator
            Group {
                if case .transcribing(let p) = pipeline.state {
                    VStack(spacing: 6) {
                        ProgressView(value: p)
                            .progressViewStyle(.linear)
                            .tint(.blue)
                            .padding(.horizontal, 48)
                            .animation(.easeInOut, value: p)
                        Text("\(Int(p * 100)) %")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } else if isActive {
                    ProgressView()
                        .controlSize(.regular)
                }
            }
            .frame(height: 44) // fixed height prevents layout jumps

            // What happens if the user leaves the app
            if isActive {
                Label(backgroundNote, systemImage: "rectangle.portrait.and.arrow.forward")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(14)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
                    .padding(.horizontal, 24)
            }

            if case .hot = pipeline.state {
                VStack(spacing: 12) {
                    ProgressView()
                    Button {
                        pipeline.chooseHeat(.ignore)
                    } label: {
                        Label("Ignorar y continuar", systemImage: "flame")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.orange)
                    Button {
                        pipeline.chooseHeat(.transcribeOnly)
                    } label: {
                        Label("Ignorar y solo transcribir", systemImage: "text.alignleft")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                    }
                    .buttonStyle(.bordered)
                    Text("Solo transcribir calienta menos el iPhone. Podrás generar el resumen más tarde desde la transcripción. Puedes desactivar este aviso en Ajustes.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 32)
            }

            if case .interrupted = pipeline.state {
                VStack(spacing: 12) {
                    Button {
                        onReprocess()
                    } label: {
                        Label("Reprocesar audio", systemImage: "arrow.clockwise")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                    }
                    .buttonStyle(.borderedProminent)
                    Button("Ahora no") { onDismiss() }
                }
                .padding(.horizontal, 32)
            }

            Spacer()
        }
        .padding()
        // Prevent accidental swipe-dismiss while Whisper is running
        .interactiveDismissDisabled(isActive || pipeline.state == .hot)
        .onChange(of: pipeline.state) { _, newState in
            handleStateChange(newState)
        }
        .alert("Error al procesar", isPresented: $showingError) {
            Button("Aceptar") { onDismiss() }
        } message: {
            Text(errorMessage)
        }
    }

    // MARK: - Computed State Properties

    private var backgroundNote: String {
        "Mantén la app abierta hasta que termine. Si sales, el proceso se detendrá y podrás volver a procesar el audio."
    }

    private var isActive: Bool {
        switch pipeline.state {
        case .transcribing, .summarizing, .saving: return true
        default: return false
        }
    }

    private var iconColor: Color {
        switch pipeline.state {
        case .done:   return .green
        case .hot:    return .orange
        case .failed: return .red
        case .interrupted: return .orange
        default:      return .blue
        }
    }

    private var stateIcon: String {
        switch pipeline.state {
        case .idle:          return "waveform"
        case .hot:           return "thermometer.high"
        case .transcribing:  return "waveform.and.mic"
        case .summarizing:   return "text.quote"
        case .saving:        return "square.and.arrow.down"
        case .done:          return "checkmark.circle.fill"
        case .failed:        return "exclamationmark.triangle.fill"
        case .interrupted:   return "pause.circle.fill"
        }
    }

    private var stateTitle: String {
        switch pipeline.state {
        case .idle:                   return "Preparando…"
        case .hot:                    return "El iPhone está caliente"
        case .transcribing(let p):    return p > 0 ? "Transcribiendo… \(Int(p * 100)) %" : (pipeline.modelNeedsPreparing ? "Preparando el modelo…" : "Cargando el modelo…")
        case .summarizing:            return "Generando resumen…"
        case .saving:                 return "Guardando…"
        case .done:                   return "¡Listo!"
        case .failed:                 return "Algo salió mal"
        case .interrupted:            return "Proceso interrumpido"
        }
    }

    private var stateSubtitle: String {
        switch pipeline.state {
        case .idle:          return "Cargando el modelo de transcripción"
        case .hot:           return "Esperaremos a que se enfríe un poco antes de empezar. Si prefieres no esperar, elige una opción:"
        case .transcribing(let p):
            if p == 0 && pipeline.modelNeedsPreparing {
                return "Después de instalar o actualizar la app, iOS tiene que preparar el modelo de transcripción para el chip del iPhone. Solo pasa una vez por actualización y puede tardar 5–10 minutos. No cierres la app."
            }
            return "Convirtiendo el audio en texto en tu iPhone"
        case .summarizing:   return "La IA local está resumiendo el mensaje (sin internet)"
        case .saving:        return "Guardando la transcripción"
        case .done:          return "Tu mensaje de voz ha sido transcrito y resumido"
        case .failed(let m): return m
        case .interrupted:   return "Saliste de la app antes de que terminara. Puedes volver a procesar el audio ahora."
        }
    }

    // MARK: - State Changes

    private func handleStateChange(_ newState: TranscriptionPipeline.State) {
        switch newState {
        case .done:
            Task {
                // Let the user see the green checkmark for a moment
                try? await Task.sleep(for: .seconds(1.2))
                onDismiss()
            }
        case .failed(let message):
            errorMessage = message
            showingError = true
        default:
            break
        }
    }
}
