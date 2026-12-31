import SwiftData
import AVFoundation
import Foundation

/// Orchestrates the full pipeline:
/// audio file → Whisper transcription → save → LLM summary → update record.
/// The two models never run at the same time (lower RAM and heat).
@MainActor
@Observable
final class TranscriptionPipeline {

    // MARK: - State

    enum State: Equatable {
        case idle
        case transcribing(progress: Double)
        case summarizing
        case saving
        case done(AudioTranscript)
        case failed(String)
        /// The user left the app mid-way; offer "Reprocesar".
        case interrupted
        /// The iPhone is hot: waiting to cool down, or for the user to choose.
        case hot

        static func == (lhs: State, rhs: State) -> Bool {
            switch (lhs, rhs) {
            case (.idle, .idle): return true
            case (.transcribing(let a), .transcribing(let b)): return a == b
            case (.summarizing, .summarizing): return true
            case (.saving, .saving): return true
            case (.done(let a), .done(let b)): return a.id == b.id
            case (.failed(let a), .failed(let b)): return a == b
            case (.interrupted, .interrupted): return true
            case (.hot, .hot): return true
            default: return false
            }
        }
    }

    var state: State = .idle

    // MARK: - Heat warning

    enum HeatChoice { case ignore, transcribeOnly }
    static let heatWarningKey = "thermalWarningEnabled"
    private var heatChoice: HeatChoice?

    /// Called from the warning's buttons.
    func chooseHeat(_ choice: HeatChoice) { heatChoice = choice }

    private static var isHot: Bool {
        ProcessInfo.processInfo.thermalState.rawValue >= ProcessInfo.ThermalState.serious.rawValue
    }

    /// If the phone is hot (and the warning is on), wait until it cools down or the user picks an option.
    /// Returns whether the AI summary should be skipped.
    private func handleHeat() async -> Bool {
        let enabled = UserDefaults.standard.object(forKey: Self.heatWarningKey) as? Bool ?? true
        guard enabled, Self.isHot else { return false }
        heatChoice = nil
        state = .hot
        while heatChoice == nil && Self.isHot {
            try? await Task.sleep(for: .seconds(2))
        }
        return heatChoice == .transcribeOnly
    }

    /// True when iOS still has to prepare the Whisper model for this app build (slow, one time).
    var modelNeedsPreparing = false

    // MARK: - Dependencies

    private let whisper = WhisperEngine()
    private let llm = LLMSummaryEngine()
    private let keywordEngine = SummaryEngine()
    private let modelContext: ModelContext

    init(modelContext: ModelContext) {
        self.modelContext = modelContext
    }

    // MARK: - Pipeline Entry Point

    /// Runs the full pipeline for an audio file inside `AppConstants.audioDirectoryURL`.
    /// Needs the app open: if the user leaves, it stops and `state` becomes `.interrupted`
    /// so the audio can be reprocessed. Reprocessing reuses an already saved transcript.
    func process(audioFileName: String) async {
        let audioURL = AppConstants.audioDirectoryURL.appendingPathComponent(audioFileName)

        guard FileManager.default.fileExists(atPath: audioURL.path) else {
            state = .failed("No se encontró el archivo de audio.")
            return
        }

        // A chat may be open with the AI loaded: free it before loading Whisper.
        await ChatEngine.shared.unload()

        // Reprocessing: if the transcript was already saved, only redo the summary.
        let existing = try? modelContext.fetch(
            FetchDescriptor<AudioTranscript>(predicate: #Predicate { $0.audioFileName == audioFileName })
        ).first

        let skipSummary = await handleHeat()

        let record: AudioTranscript
        if let existing, !existing.rawTranscript.isEmpty {
            record = existing
        } else {
            // --- Step 1: Transcribe ---
            modelNeedsPreparing = !WhisperEngine.isPreparedForThisBuild(ModelSelection.transcription)
            state = .transcribing(progress: 0)
            let output: WhisperEngine.Output
            do {
                output = try await whisper.transcribe(audioURL: audioURL, model: ModelSelection.transcription) { [weak self] progress in
                    Task { @MainActor [weak self] in
                        guard let self, case .transcribing = self.state else { return }
                        self.state = .transcribing(progress: progress)
                    }
                }
            } catch WhisperEngine.TranscriptionError.interrupted {
                state = .interrupted
                return
            } catch {
                state = AppLifecycle.leftApp.isSet
                    ? .interrupted
                    : .failed("Error al transcribir: \(error.localizedDescription)")
                return
            }

            // --- Step 2: Save the transcript right away (never lose it) ---
            state = .saving
            let duration = await audioDuration(for: audioURL)
            record = AudioTranscript(
                audioFileName: audioFileName,
                audioDurationSeconds: duration,
                rawTranscript: output.text,
                summary: "",
                keywords: keywordEngine.extractKeywords(from: output.text, top: 6),
                language: output.language
            )
            modelContext.insert(record)
            try? modelContext.save()
        }

        // --- Step 3: AI summary (skipped if the user chose "solo transcribir") ---
        if skipSummary {
            try? modelContext.save()
            state = .done(record) // "Generar resumen" is available in the transcript screen
            return
        }
        state = .summarizing
        do {
            record.summary = try await llm.summarize(record.rawTranscript, language: record.language, model: ModelSelection.summary)
        } catch LLMSummaryEngine.SummaryError.interrupted {
            state = .interrupted // transcript is saved; reprocessing only redoes the summary
            return
        } catch {
            record.summary = keywordEngine.summarize(record.rawTranscript) // simple fallback
        }

        do {
            try modelContext.save()
        } catch {
            state = .failed("Error al guardar: \(error.localizedDescription)")
            return
        }
        state = .done(record)
    }

    func reset() {
        state = .idle
    }

    // MARK: - Helpers

    private func audioDuration(for url: URL) async -> Double {
        let asset = AVURLAsset(url: url)
        let duration = try? await asset.load(.duration)
        return duration?.seconds ?? 0
    }
}
