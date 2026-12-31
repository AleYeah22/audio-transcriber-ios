import SwiftUI

/// Tracks which models are downloaded / selected and runs downloads with progress.
/// Shared by the first-launch screen and Ajustes.
@MainActor
@Observable
final class ModelStore {

    enum Job: Equatable {
        case downloading(Double)
        case preparing
        case failed(String)
    }

    var selectedTranscription: TranscriptionModel {
        didSet { UserDefaults.standard.set(selectedTranscription.rawValue, forKey: ModelSelection.transcriptionKey) }
    }
    var selectedSummary: SummaryModel {
        didSet { UserDefaults.standard.set(selectedSummary.rawValue, forKey: ModelSelection.summaryKey) }
    }

    /// In-progress or failed jobs, keyed by model id.
    private(set) var jobs: [String: Job] = [:]
    /// Bumped after downloads/deletes so views re-read disk state.
    private(set) var revision = 0

    init() {
        selectedTranscription = ModelSelection.transcription
        selectedSummary = ModelSelection.summary
    }

    // MARK: - State

    func isDownloaded(_ m: TranscriptionModel) -> Bool { _ = revision; return WhisperEngine.isDownloaded(m) }
    func isDownloaded(_ m: SummaryModel) -> Bool { _ = revision; return LLMSummaryEngine.isDownloaded(m) }

    func job(_ id: String) -> Job? { jobs[id] }
    var isBusy: Bool { jobs.values.contains { if case .failed = $0 { return false } else { return true } } }

    /// Both selected models are on the device → the app can be used.
    var isReady: Bool { isDownloaded(selectedTranscription) && isDownloaded(selectedSummary) }

    // MARK: - Actions

    func download(_ m: TranscriptionModel) async {
        guard jobs[m.id] == nil || jobs[m.id].map({ if case .failed = $0 { true } else { false } }) == true else { return }
        jobs[m.id] = .downloading(0)
        do {
            try await WhisperEngine.downloadModel(m, progress: { p in
                Task { @MainActor in
                    if case .downloading = self.jobs[m.id] { self.jobs[m.id] = .downloading(p) }
                }
            }, preparing: {
                Task { @MainActor in
                    self.jobs[m.id] = .preparing
                }
            })
            jobs[m.id] = nil
        } catch {
            jobs[m.id] = .failed(error.localizedDescription)
        }
        revision += 1
    }

    func download(_ m: SummaryModel) async {
        guard jobs[m.id] == nil || jobs[m.id].map({ if case .failed = $0 { true } else { false } }) == true else { return }
        jobs[m.id] = .downloading(0)
        do {
            try await LLMSummaryEngine.downloadModel(m) { p in
                Task { @MainActor in
                    if case .downloading = self.jobs[m.id] { self.jobs[m.id] = .downloading(p) }
                }
            }
            jobs[m.id] = nil
        } catch {
            jobs[m.id] = .failed(error.localizedDescription)
        }
        revision += 1
    }

    /// Downloads whatever the current selection is missing (first launch).
    func downloadSelected() async {
        UIApplication.shared.isIdleTimerDisabled = true // keep the screen on while downloading
        defer { UIApplication.shared.isIdleTimerDisabled = false }
        if !isDownloaded(selectedTranscription) { await download(selectedTranscription) }
        if !isDownloaded(selectedSummary) { await download(selectedSummary) }
    }

    func delete(_ m: TranscriptionModel) { WhisperEngine.deleteModel(m); revision += 1 }
    func delete(_ m: SummaryModel) { LLMSummaryEngine.deleteModel(m); revision += 1 }
}
