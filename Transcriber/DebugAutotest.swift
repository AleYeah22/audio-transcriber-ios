#if DEBUG
import Foundation
import SwiftData

/// Debug-only end-to-end check. Launch with `-autotest /path/to/audio.opus`.
/// Downloads models if needed, runs the full pipeline and prints the result.
enum DebugAutotest {
    static func runIfRequested(container: ModelContainer) async {
        guard let path = UserDefaults.standard.string(forKey: "autotest") else { return }
        let t0 = Date()
        print("AUTOTEST start \(path)")
        do {
            if !WhisperEngine.isDownloaded(ModelSelection.transcription) {
                try await WhisperEngine.downloadModel(ModelSelection.transcription, progress: { _ in })
            }
            print("AUTOTEST whisper ready \(Int(Date().timeIntervalSince(t0)))s")
            if UserDefaults.standard.string(forKey: "autotestSkipLLM") == nil {
                try await LLMSummaryEngine.downloadModel(ModelSelection.summary) { _ in }
                print("AUTOTEST llm ready \(Int(Date().timeIntervalSince(t0)))s")
            }
            let name = try AudioImporter.importAudio(from: URL(fileURLWithPath: path))
            let pipeline = TranscriptionPipeline(modelContext: container.mainContext)
            await pipeline.process(audioFileName: name)
            switch pipeline.state {
            case .done(let r):
                print("AUTOTEST OK lang=\(r.language) dur=\(r.audioDurationSeconds)\nTRANSCRIPT: \(r.rawTranscript)\nSUMMARY: \(r.summary)\nKEYWORDS: \(r.keywords)")
            default:
                print("AUTOTEST FAIL \(pipeline.state)")
            }
        } catch {
            print("AUTOTEST ERROR \(error)")
        }
        print("AUTOTEST end \(Int(Date().timeIntervalSince(t0)))s")
    }
}
#endif
