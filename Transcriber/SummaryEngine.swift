import NaturalLanguage
import Foundation

/// Extractive summarizer using Apple's NaturalLanguage framework.
/// No model download — runs entirely on-device in milliseconds.
struct SummaryEngine {

    // MARK: - Public API

    /// Returns a 2–3 sentence extractive summary of the given text.
    func summarize(_ text: String, maxSentences: Int = 3) -> String {
        let sentences = splitIntoSentences(text)

        // If the text is already short, return it as-is
        guard sentences.count > maxSentences else {
            return text.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        let keywords = extractKeywords(from: text, top: 15)
        let scores = scoreSentences(sentences, keywords: keywords)

        // Pick top N sentences and restore their original order
        let topIndices = scores
            .enumerated()
            .sorted { $0.element > $1.element }
            .prefix(maxSentences)
            .map(\.offset)
            .sorted()

        return topIndices
            .map { sentences[$0] }
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Extracts the top N meaningful keywords from the text.
    /// Works in Spanish, English, and all other NLTagger-supported languages.
    func extractKeywords(from text: String, top n: Int = 10) -> [String] {
        let tagger = NLTagger(tagSchemes: [.lexicalClass])
        tagger.string = text

        // Hint the dominant language so NLTagger handles Spanish morphology correctly
        if let lang = NLLanguageRecognizer.dominantLanguage(for: text) {
            tagger.setLanguage(lang, range: text.startIndex..<text.endIndex)
        }

        var frequencies: [String: Int] = [:]
        let options: NLTagger.Options = [.omitWhitespace, .omitPunctuation, .omitOther]

        tagger.enumerateTags(
            in: text.startIndex..<text.endIndex,
            unit: .word,
            scheme: .lexicalClass,
            options: options
        ) { tag, range in
            guard let tag else { return true }
            if tag == .noun || tag == .verb {
                let word = String(text[range]).lowercased()
                if word.count > 3 && !spanishStopWords.contains(word) {
                    frequencies[word, default: 0] += 1
                }
            }
            return true
        }

        return frequencies
            .sorted { $0.value > $1.value }
            .prefix(n)
            .map(\.key)
    }

    // MARK: - Private Helpers

    private func splitIntoSentences(_ text: String) -> [String] {
        var sentences: [String] = []
        let tokenizer = NLTokenizer(unit: .sentence)
        tokenizer.string = text
        tokenizer.enumerateTokens(in: text.startIndex..<text.endIndex) { range, _ in
            let sentence = String(text[range])
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !sentence.isEmpty { sentences.append(sentence) }
            return true
        }
        return sentences
    }

    private func scoreSentences(_ sentences: [String], keywords: [String]) -> [Double] {
        sentences.map { sentence in
            let lower = sentence.lowercased()
            return keywords.reduce(0.0) { score, keyword in
                score + (lower.contains(keyword) ? 1.0 : 0.0)
            }
        }
    }

    // MARK: - Spanish Stop Words

    private let spanishStopWords: Set<String> = [
        "para", "pero", "como", "cuando", "donde", "quien", "cual",
        "esto", "esta", "este", "estos", "estas", "esos", "esas",
        "todo", "toda", "todos", "todas", "algo", "alguien", "nada",
        "muy", "bien", "más", "menos", "también", "tampoco", "pues",
        "bueno", "vale", "hola", "oye", "entonces", "después", "antes",
        "that", "this", "with", "from", "they", "have", "been",
        "were", "said", "each", "which", "their", "time", "will"
    ]
}
