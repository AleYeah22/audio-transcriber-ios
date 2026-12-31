import Foundation
import UniformTypeIdentifiers

/// Copies a voice note that was shared/opened into the app (WhatsApp → Share → Transcriber)
/// into Documents/Audio and returns its new filename.
nonisolated enum AudioImporter {

    enum ImportError: LocalizedError {
        case notAudio
        var errorDescription: String? { "El archivo compartido no es un audio." }
    }

    static func importAudio(from url: URL) throws -> String {
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }

        var ext = url.pathExtension.lowercased()
        if ext.isEmpty { ext = "opus" } // WhatsApp voice notes are Ogg/Opus
        if let type = UTType(filenameExtension: ext), !type.conforms(to: .audio), !type.conforms(to: .audiovisualContent) {
            throw ImportError.notAudio
        }

        let filename = UUID().uuidString + "." + ext
        let destination = AppConstants.audioDirectoryURL.appendingPathComponent(filename)
        try FileManager.default.copyItem(at: url, to: destination)

        // iOS drops "Open in" files into Documents/Inbox — clean that up.
        if url.path.contains("/Documents/Inbox/") {
            try? FileManager.default.removeItem(at: url)
        }
        return filename
    }
}
