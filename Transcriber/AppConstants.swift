import Foundation

/// Central place for app-wide constants and storage locations.
nonisolated enum AppConstants {

    // MARK: - Models
    // See ModelCatalog.swift for the selectable transcription / summary models.

    // MARK: - Storage

    /// Where imported voice notes are kept: Documents/Audio (visible in the Files app).
    static var audioDirectoryURL: URL {
        let url = URL.documentsDirectory.appending(path: "Audio", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// Kept for compatibility with existing code (`AudioTranscript.audioFileURL`).
    static var sharedContainerURL: URL { audioDirectoryURL }

    /// Downloaded models live in Application Support (never purged by iOS, unlike Caches)
    /// and are excluded from iCloud backup.
    static var modelsDirectoryURL: URL {
        var url = URL.applicationSupportDirectory.appending(path: "Models", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? url.setResourceValues(values)
        return url
    }

    static var whisperDownloadBase: URL {
        modelsDirectoryURL.appending(path: "whisperkit", directoryHint: .isDirectory)
    }

    static var huggingFaceCacheURL: URL {
        modelsDirectoryURL.appending(path: "huggingface", directoryHint: .isDirectory)
    }

    /// Must run before any Hugging Face client is created so the LLM is cached
    /// in Application Support instead of Library/Caches.
    static func configureModelStorage() {
        setenv("HF_HUB_CACHE", huggingFaceCacheURL.path, 1)
    }

    // MARK: - UserDefaults keys

    static let whisperFolderKey = "whisperModelRelativePath"
    static let whisperReadyKey = "whisperReady"
    static let llmReadyKey = "llmReady"
}
