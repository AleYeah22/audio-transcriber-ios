import Foundation

// MARK: - Transcription models (WhisperKit, Core ML)

/// Whisper variants officially supported on iPhone 15 (A16) by WhisperKit.
nonisolated enum TranscriptionModel: String, CaseIterable, Identifiable, Sendable {
    case small = "openai_whisper-small"
    case largeTurbo = "openai_whisper-large-v3-v20240930_turbo_632MB"

    var id: String { rawValue }
    static let recommended: TranscriptionModel = .largeTurbo

    var name: String {
        switch self {
        case .small: return "Whisper Small"
        case .largeTurbo: return "Whisper Large v3 Turbo"
        }
    }

    var badge: String {
        switch self {
        case .small: return "Rápido"
        case .largeTurbo: return "Más preciso"
        }
    }

    var sizeText: String {
        switch self {
        case .small: return "470 MB"
        case .largeTurbo: return "630 MB"
        }
    }

    var detail: String {
        switch self {
        case .small:
            return "Transcribe muy rápido, pero se equivoca más con nombres, jerga y audios con ruido."
        case .largeTurbo:
            return "El modelo más preciso que funciona en el iPhone 15. Entiende mucho mejor nombres, jerga y acentos. Tarda un poco más."
        }
    }
}

// MARK: - Summary models (MLX LLMs)

nonisolated enum SummaryModel: String, CaseIterable, Identifiable, Sendable {
    case qwen3_1_7b = "mlx-community/Qwen3-1.7B-4bit"
    case qwen3_5_2b = "mlx-community/Qwen3.5-2B-4bit"
    case qwen3_4b = "mlx-community/Qwen3-4B-4bit"

    var id: String { rawValue }
    static let recommended: SummaryModel = .qwen3_1_7b

    var name: String {
        switch self {
        case .qwen3_1_7b: return "Qwen3 1.7B"
        case .qwen3_5_2b: return "Qwen3.5 2B"
        case .qwen3_4b: return "Qwen3 4B"
        }
    }

    var badge: String {
        switch self {
        case .qwen3_1_7b: return "Rápido"
        case .qwen3_5_2b: return "Equilibrado"
        case .qwen3_4b: return "Avanzado"
        }
    }

    var sizeText: String {
        switch self {
        case .qwen3_1_7b: return "1 GB"
        case .qwen3_5_2b: return "1,8 GB"
        case .qwen3_4b: return "2,3 GB"
        }
    }

    var detail: String {
        switch self {
        case .qwen3_1_7b:
            return "Resúmenes en pocos segundos. Puede inventar o confundir detalles de vez en cuando."
        case .qwen3_5_2b:
            return "Modelo más nuevo, entiende mejor el español coloquial. Algo más lento."
        case .qwen3_4b:
            return "Los mejores resúmenes, pero es lento y usa casi toda la memoria del iPhone 15: el móvil se calienta y la app podría cerrarse con audios largos."
        }
    }

    var eosTokens: Set<String> { ["<|im_end|>"] }
}

// MARK: - Selection

nonisolated enum ModelSelection {
    static let transcriptionKey = "selectedTranscriptionModel"
    static let summaryKey = "selectedSummaryModel"

    static var transcription: TranscriptionModel {
        UserDefaults.standard.string(forKey: transcriptionKey).flatMap(TranscriptionModel.init) ?? .recommended
    }

    static var summary: SummaryModel {
        UserDefaults.standard.string(forKey: summaryKey).flatMap(SummaryModel.init) ?? .recommended
    }
}
