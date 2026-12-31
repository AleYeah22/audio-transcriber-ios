import SwiftData
import Foundation

@Model
final class AudioTranscript {

    // MARK: - Stored Properties

    var id: UUID
    var dateCreated: Date

    /// Filename (not full path) inside the App Group shared container.
    var audioFileName: String

    /// Duration of the original audio in seconds.
    var audioDurationSeconds: Double

    /// The raw transcription produced by Whisper.
    var rawTranscript: String

    /// The extractive summary produced by SummaryEngine.
    var summary: String

    /// Top keywords extracted from the transcript.
    var keywords: [String]

    /// BCP-47 language tag used for transcription (e.g. "es", "en").
    var language: String

    // MARK: - Init

    init(
        audioFileName: String,
        audioDurationSeconds: Double,
        rawTranscript: String,
        summary: String,
        keywords: [String],
        language: String = "es"
    ) {
        self.id = UUID()
        self.dateCreated = .now
        self.audioFileName = audioFileName
        self.audioDurationSeconds = audioDurationSeconds
        self.rawTranscript = rawTranscript
        self.summary = summary
        self.keywords = keywords
        self.language = language
    }

    // MARK: - Computed Helpers

    /// Resolved URL for the audio file in the shared container.
    var audioFileURL: URL {
        AppConstants.sharedContainerURL.appendingPathComponent(audioFileName)
    }

    /// Human-readable duration string, e.g. "1:32".
    var formattedDuration: String {
        let total = Int(audioDurationSeconds)
        let minutes = total / 60
        let seconds = total % 60
        return String(format: "%d:%02d", minutes, seconds)
    }
}
