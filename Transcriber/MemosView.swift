import SwiftUI

/// A single chat with yourself: same look as the AI chat, without the AI.
struct MemosView: View {

    @State private var store = MemoStore()
    /// Kept if the screen closes (e.g. an audio arrives while writing).
    @AppStorage("memoDraft") private var draft = ""
    @State private var confirmingClear = false
    @State private var scrollPosition = ScrollPosition()

    private var trimmedDraft: String { draft.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 12) {
                if store.memos.isEmpty && !store.loadFailed { intro }
                ForEach(store.memos) { memo in
                    MemoBubble(memo: memo) {
                        withAnimation { store.delete(memo) }
                    }
                }
                if let error = store.errorMessage {
                    Label(error, systemImage: "exclamationmark.triangle")
                        .font(.footnote)
                        .foregroundStyle(.red)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding()
        }
        .defaultScrollAnchor(store.memos.isEmpty ? .top : .bottom)
        .scrollPosition($scrollPosition)
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom) { inputBar }
        .navigationTitle("Memos")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    confirmingClear = true
                } label: {
                    Label("Borrar todos los memos", systemImage: "trash")
                }
                .disabled(store.memos.isEmpty)
            }
        }
        .alert("¿Borrar todos los memos?", isPresented: $confirmingClear) {
            Button("Borrar todos", role: .destructive) { store.clear() }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("No se pueden recuperar.")
        }
    }

    private var intro: some View {
        VStack(spacing: 14) {
            Image(systemName: "note.text")
                .font(.system(size: 48))
                .foregroundStyle(Color.accentColor)
            Text("Escríbete a ti mismo")
                .font(.title3.bold())
            Text("Guarda ideas, recordatorios o lo que quieras. Los memos se quedan en tu iPhone. Mantén pulsado uno para copiarlo o borrarlo.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(.vertical, 30)
    }

    private var inputBar: some View {
        HStack(alignment: .bottom, spacing: 10) {
            TextField("Escribe un memo", text: $draft, axis: .vertical)
                .lineLimit(1...5)
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background(.background.secondary, in: RoundedRectangle(cornerRadius: 20))
            Button(action: send) {
                Image(systemName: "arrow.up.circle.fill")
                    .font(.system(size: 34))
            }
            .disabled(trimmedDraft.isEmpty || store.loadFailed)
            .accessibilityLabel("Guardar memo")
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(.bar)
    }

    private func send() {
        guard !trimmedDraft.isEmpty, store.add(trimmedDraft) else { return }
        draft = ""
        withAnimation { scrollPosition.scrollTo(edge: .bottom) }
    }
}

// MARK: - Bubble

private struct MemoBubble: View {
    let memo: Memo
    let onDelete: () -> Void

    var body: some View {
        VStack(alignment: .trailing, spacing: 4) {
            Text(memo.text)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .foregroundStyle(.white)
                .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 18))
                .contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: 18))
                .contextMenu {
                    Button("Copiar", systemImage: "doc.on.doc") { UIPasteboard.general.string = memo.text }
                    ShareLink(item: memo.text) { Label("Compartir", systemImage: "square.and.arrow.up") }
                    Button("Borrar", systemImage: "trash", role: .destructive, action: onDelete)
                }
            Text(memo.date.formatted(.dateTime.day().month(.abbreviated).year().hour().minute().locale(Locale(identifier: "es_ES"))))
                .font(.caption2)
                .foregroundStyle(.secondary)
                .padding(.trailing, 6)
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
        .padding(.leading, 36)
    }
}
