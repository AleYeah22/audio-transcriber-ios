import SwiftUI
import SwiftData

@main
struct TranscriberApp: App {

    @AppStorage("onboardingDone") private var onboardingDone = false
    @State private var modelStore = ModelStore()
    @State private var pendingAudioFileName: String? = nil
    @State private var importError: String? = nil

    @Environment(\.scenePhase) private var scenePhase

    init() {
        AppConstants.configureModelStorage()
    }

    var sharedModelContainer: ModelContainer = {
        let schema = Schema([AudioTranscript.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: false)
        do {
            return try ModelContainer(for: schema, configurations: [config])
        } catch {
            fatalError("No se pudo crear el ModelContainer: \(error)")
        }
    }()

    var body: some Scene {
        WindowGroup {
            Group {
                if onboardingDone {
                    ContentView(pendingAudioFileName: $pendingAudioFileName)
                } else {
                    ModelDownloadView()
                }
            }
            .onChange(of: modelStore.isReady, initial: true) { _, ready in
                if ready && !modelStore.isBusy { onboardingDone = true }
            }
            .onChange(of: modelStore.isBusy) { _, busy in
                if !busy && modelStore.isReady { onboardingDone = true }
            }
            .onChange(of: scenePhase, initial: true) { _, phase in
                AppLifecycle.isActive = (phase != .background)
            }
            .environment(modelStore)
            .environment(\.locale, Locale(identifier: "es_ES"))
            .modelContainer(sharedModelContainer)
            #if DEBUG
            .task { await DebugAutotest.runIfRequested(container: sharedModelContainer) }
            #endif
            // WhatsApp → Share → Transcriber opens the app with the audio file URL.
            .onOpenURL { url in
                handleIncomingFile(url)
            }
            .alert("No se pudo abrir el audio", isPresented: .constant(importError != nil)) {
                Button("Aceptar") { importError = nil }
            } message: {
                Text(importError ?? "")
            }
        }
    }

    private func handleIncomingFile(_ url: URL) {
        guard url.isFileURL else { return }
        do {
            pendingAudioFileName = try AudioImporter.importAudio(from: url)
        } catch {
            importError = error.localizedDescription
        }
    }
}
