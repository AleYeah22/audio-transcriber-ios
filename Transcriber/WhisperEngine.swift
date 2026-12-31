import WhisperKit
import Foundation
import NaturalLanguage

/// Wraps WhisperKit to provide async, actor-safe transcription.
/// The model is loaded fresh for each transcription and released immediately
/// after — this avoids holding the model in RAM while the LLM summarizer runs.
actor WhisperEngine {

    struct Output: Sendable {
        let text: String
        /// "es" or "en"
        let language: String
    }

    // MARK: - Download / storage

    private static func pathKey(_ model: TranscriptionModel) -> String { "whisperPath." + model.rawValue }

    /// Downloads a Whisper model once, then loads it one time so iOS compiles it
    /// for the Neural Engine now (otherwise the first transcription is very slow).
    static func downloadModel(
        _ model: TranscriptionModel,
        progress: @escaping @Sendable (Double) -> Void,
        preparing: @escaping @Sendable () -> Void = {}
    ) async throws {
        let folder = try await WhisperKit.download(
            variant: model.rawValue,
            downloadBase: AppConstants.whisperDownloadBase
        ) { p in
            progress(p.fractionCompleted)
        }
        // Store the path relative to the models directory: the absolute app
        // container path changes when the app is reinstalled/updated.
        let root = AppConstants.modelsDirectoryURL.standardizedFileURL.path
        let full = folder.standardizedFileURL.path
        let relative = full.hasPrefix(root) ? String(full.dropFirst(root.count + 1)) : full

        preparing()
        let pipe = try await WhisperKit(WhisperKitConfig(
            model: model.rawValue, modelFolder: folder.path,
            verbose: false, logLevel: .error, prewarm: true, load: true, download: false
        ))
        await pipe.unloadModels()
        markPrepared(model)

        UserDefaults.standard.set(relative, forKey: pathKey(model))
    }

    static func modelFolderURL(_ model: TranscriptionModel) -> URL? {
        var stored = UserDefaults.standard.string(forKey: pathKey(model))
        if stored == nil, model == .small { // first version of the app
            stored = UserDefaults.standard.string(forKey: AppConstants.whisperFolderKey)
        }
        guard let stored else { return nil }
        let url = stored.hasPrefix("/")
            ? URL(fileURLWithPath: stored)
            : AppConstants.modelsDirectoryURL.appending(path: stored)
        return FileManager.default.fileExists(atPath: url.appending(path: "TextDecoder.mlmodelc").path) ? url : nil
    }

    static func isDownloaded(_ model: TranscriptionModel) -> Bool { modelFolderURL(model) != nil }

    // MARK: - "Prepared for this app build" tracking
    // iOS recompiles Core ML models for the Neural Engine after every app install/update,
    // which takes minutes for large models. We track it only to tell the user what's going on.

    private static var buildStamp: String {
        let url = Bundle.main.executableURL ?? Bundle.main.bundleURL
        let date = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
        return "\(Bundle.main.infoDictionary?["CFBundleVersion"] ?? "")-\(Int(date.timeIntervalSince1970))"
    }

    static func isPreparedForThisBuild(_ model: TranscriptionModel) -> Bool {
        UserDefaults.standard.string(forKey: "whisperPrepared." + model.rawValue) == buildStamp
    }

    static func markPrepared(_ model: TranscriptionModel) {
        UserDefaults.standard.set(buildStamp, forKey: "whisperPrepared." + model.rawValue)
    }

    static func deleteModel(_ model: TranscriptionModel) {
        if let url = modelFolderURL(model) { try? FileManager.default.removeItem(at: url) }
        UserDefaults.standard.removeObject(forKey: pathKey(model))
        if model == .small { UserDefaults.standard.removeObject(forKey: AppConstants.whisperFolderKey) }
    }

    // MARK: - Transcription

    /// Transcribes the audio file at the given URL, auto-detecting Spanish vs English.
    /// - Parameter onProgress: called with 0.0–1.0 during transcription.
    func transcribe(
        audioURL: URL,
        model: TranscriptionModel,
        onProgress: (@Sendable (Double) -> Void)? = nil
    ) async throws -> Output {

        guard let folder = Self.modelFolderURL(model) else {
            throw TranscriptionError.modelMissing
        }

        // Load fresh each time and let it go out of scope afterwards.
        let pipe = try await WhisperKit(WhisperKitConfig(
            model: model.rawValue,
            modelFolder: folder.path,
            verbose: false,
            logLevel: .error,
            prewarm: false,
            load: true,
            download: false
        ))
        Self.markPrepared(model)

        // Detect language, but only choose between Spanish and English:
        // short or noisy voice notes are often mis-detected as pt/ca/gl/it.
        var language = "es"
        if let detected = try? await pipe.detectLanguage(audioPath: audioURL.path) {
            #if DEBUG
            print("LANGDETECT \(detected.language) \(detected.langProbs.sorted { $0.value > $1.value }.prefix(5))")
            #endif
            if detected.language == "en" { language = "en" }
        }

        let duration = max(Self.audioDuration(audioURL), 1)
        var text = try await run(pipe, audioURL: audioURL, language: language, duration: duration, onProgress: onProgress)

        // Safety net: if the text doesn't look like the language we picked
        // (or Whisper says "[speaking in foreign language]"), try the other one.
        if !Self.looksLike(text, language: language) {
            let other = language == "es" ? "en" : "es"
            let retry = try await run(pipe, audioURL: audioURL, language: other, duration: duration, lenient: true, onProgress: onProgress)
            #if DEBUG
            print("RETRY first[\(language)]=\(text) | retry[\(other)]=\(retry)")
            #endif
            if Self.score(retry, language: other) > Self.score(text, language: language) {
                text = retry
                language = other
            }
        }
        await pipe.unloadModels()

        guard !text.isEmpty, !Self.isPlaceholder(text) else {
            throw TranscriptionError.emptyResult
        }
        onProgress?(1.0)
        return Output(text: text, language: language)
    }

    private func run(
        _ pipe: WhisperKit,
        audioURL: URL,
        language: String,
        duration: Double,
        lenient: Bool = false,
        onProgress: (@Sendable (Double) -> Void)?
    ) async throws -> String {
        let options = DecodingOptions(
            task: .transcribe,
            language: language,
            temperature: 0,
            usePrefillPrompt: true,
            detectLanguage: false,
            skipSpecialTokens: true,
            withoutTimestamps: true,
            // Lenient retry: don't throw away segments Whisper is unsure about.
            logProbThreshold: lenient ? nil : -1.0,
            firstTokenLogProbThreshold: lenient ? nil : -1.5,
            noSpeechThreshold: lenient ? nil : 0.6,
            chunkingStrategy: lenient ? ChunkingStrategy.none : .vad
        )
        let results = try await pipe.transcribe(
            audioPath: audioURL.path,
            decodeOptions: options
        ) { progress in
            // Each window covers up to 30 s of audio.
            let done = Double(progress.windowId) * 30.0 / duration
            onProgress?(min(max(done, 0.02), 0.98))
            return AppLifecycle.leftApp.isSet ? false : nil // false = stop
        }
        if AppLifecycle.leftApp.isSet {
            throw TranscriptionError.interrupted
        }
        return results
            .map(\.text)
            .joined(separator: " ")
            .replacingOccurrences(of: "  ", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Language sanity checks

    /// Whisper outputs things like "[Speaking in Spanish]" / "(speaking in foreign language)"
    /// when it was forced into the wrong language.
    private static func isPlaceholder(_ text: String) -> Bool {
        let stripped = text.replacingOccurrences(of: #"[\[\(][^\]\)]*[\]\)]"#, with: "", options: .regularExpression)
        return stripped.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters)).isEmpty
    }

    /// Probability (0–1) that `text` is written in `language`, per Apple's NaturalLanguage.
    private static func score(_ text: String, language: String) -> Double {
        if text.isEmpty || isPlaceholder(text) { return 0 }
        let recognizer = NLLanguageRecognizer()
        recognizer.languageConstraints = [.spanish, .english]
        recognizer.processString(text)
        let lang: NLLanguage = language == "en" ? .english : .spanish
        return recognizer.languageHypotheses(withMaximum: 2)[lang] ?? 0
    }

    private static func looksLike(_ text: String, language: String) -> Bool {
        // Very short texts can't be judged reliably; accept them unless they're placeholders.
        if isPlaceholder(text) { return false }
        if text.split(separator: " ").count < 4 { return true }
        return score(text, language: language) >= 0.5
    }

    private static func audioDuration(_ url: URL) -> Double {
        guard let file = try? AVAudioFile(forReading: url) else { return 0 }
        return Double(file.length) / file.fileFormat.sampleRate
    }

    // MARK: - Errors

    enum TranscriptionError: LocalizedError {
        case emptyResult
        case modelMissing
        case interrupted

        var errorDescription: String? {
            switch self {
            case .emptyResult:
                return "No se detectó voz en el audio."
            case .interrupted:
                return "Saliste de la app antes de terminar."
            case .modelMissing:
                return "Falta el modelo de transcripción. Descárgalo en Ajustes."
            }
        }
    }
}

import AVFoundation
