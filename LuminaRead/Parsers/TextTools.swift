import Foundation
import NaturalLanguage

enum TextTools {
    static func sentenceRanges(in text: String) -> [NSRange] {
        ranges(in: text, unit: .sentence)
    }

    static func wordRanges(in text: String) -> [NSRange] {
        ranges(in: text, unit: .word)
    }

    private static func ranges(in text: String, unit: NLTokenUnit) -> [NSRange] {
        let tokenizer = NLTokenizer(unit: unit)
        tokenizer.string = text
        let result = tokenizer.tokens(for: text.startIndex..<text.endIndex).map { NSRange($0, in: text) }
        if result.isEmpty && unit == .sentence && !text.isEmpty {
            return [NSRange(text.startIndex..<text.endIndex, in: text)]
        }
        return result
    }

    static func wordCount(_ text: String) -> Int {
        text.split(whereSeparator: { $0.isWhitespace })
            .filter { token in token.contains { $0.isLetter || $0.isNumber } }
            .count
    }

    static func detectLanguage(_ sample: String) -> String? {
        guard sample.count >= 40 else { return nil }
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(String(sample.prefix(4000)))
        guard let language = recognizer.dominantLanguage, language != .undetermined else { return nil }
        return String(language.rawValue.prefix(2))
    }

    /// Ділить надто довгі абзаци по межах речень.
    static func splitLong(_ text: String, limit: Int) -> [String] {
        guard text.utf16.count > limit else { return [text] }
        let source = text as NSString
        var parts: [String] = []
        var current = ""
        for range in sentenceRanges(in: text) {
            let sentence = source.substring(with: range)
            if !current.isEmpty && current.utf16.count + sentence.utf16.count > limit {
                parts.append(current.trimmingCharacters(in: .whitespacesAndNewlines))
                current = ""
            }
            current += sentence
        }
        let rest = current.trimmingCharacters(in: .whitespacesAndNewlines)
        if !rest.isEmpty { parts.append(rest) }
        return parts.isEmpty ? [text] : parts
    }
}
