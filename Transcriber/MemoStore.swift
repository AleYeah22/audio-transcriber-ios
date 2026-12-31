import Foundation

/// One note the user wrote to themselves.
nonisolated struct Memo: Identifiable, Codable, Equatable, Sendable {
    var id = UUID()
    var date = Date.now
    var text: String
}

/// The user's memos, saved on the device as JSON and never sent anywhere.
@MainActor
@Observable
final class MemoStore {

    private(set) var memos: [Memo] = []
    /// The saved file exists but can't be read. Saving is blocked so it is never overwritten.
    private(set) var loadFailed = false
    var errorMessage: String?

    private let fileURL: URL

    init() {
        let folder = URL.applicationSupportDirectory
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        fileURL = folder.appending(path: "memos.json")
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return }
        do {
            memos = try JSONDecoder().decode([Memo].self, from: Data(contentsOf: fileURL))
        } catch {
            loadFailed = true
            errorMessage = "No se pudieron abrir tus memos: \(error.localizedDescription)"
        }
    }

    /// Returns whether the memo was saved.
    func add(_ text: String) -> Bool { save(memos + [Memo(text: text)]) }

    func delete(_ memo: Memo) { _ = save(memos.filter { $0.id != memo.id }) }

    func clear() { _ = save([]) }

    /// Writes first and only then updates the screen, so what is shown is always saved.
    private func save(_ updated: [Memo]) -> Bool {
        guard !loadFailed else { return false }
        do {
            try JSONEncoder().encode(updated).write(to: fileURL, options: .atomic)
            memos = updated
            errorMessage = nil
            return true
        } catch {
            errorMessage = "No se pudo guardar: \(error.localizedDescription)"
            return false
        }
    }
}
