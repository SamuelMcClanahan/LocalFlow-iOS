import Foundation

/// How dictated text is capitalized and punctuated. The words stay the same.
nonisolated public enum WritingStyle: String, CaseIterable, Sendable {
    /// No capitals and little punctuation, like a text message.
    case casual
    /// Capitals, but little punctuation.
    case relaxed
    /// Full sentences, as the models write them.
    case formal

    public func apply(to text: String) -> String {
        switch self {
        case .formal: text
        case .relaxed: Self.lighten(text)
        case .casual: Self.lowercase(Self.lighten(text))
        }
    }

    /// Drops the period that ends a line, and commas that don't separate a list.
    /// Periods between sentences stay, or the text would be hard to read.
    private static func lighten(_ text: String) -> String {
        text.components(separatedBy: "\n").map { line in
            var line = line.components(separatedBy: ". ").map(dropCommas).joined(separator: ". ")
            // Not from "..." or "5 p.m."
            if line.hasSuffix("."), line.range(of: "(\\.|\\b\\p{L}\\.\\p{L})\\.$", options: .regularExpression) == nil { line.removeLast() }
            return line
        }.joined(separator: "\n")
    }

    private static func dropCommas(_ sentence: String) -> String {
        let isList = sentence.range(of: "\\S, (?:\\S+ ){0,2}\\S+, (?:and|or) ", options: .regularExpression) != nil
        return isList ? sentence : sentence.replacingOccurrences(of: "(?<=[\\p{L}\\p{N}'’\")]), (?!(?<=\\d, )\\d)", with: " ", options: .regularExpression)
    }

    /// Acronyms keep their capitals: "US" and "us" are different words.
    private static func lowercase(_ text: String) -> String {
        var result = text
        text.enumerateSubstrings(in: text.startIndex..., options: [.byWords, .reverse]) { word, range, _, _ in
            guard let word, word == "OK" || word.range(of: "^\\p{Lu}{2,}s?$", options: .regularExpression) == nil else { return }
            result.replaceSubrange(range, with: word.lowercased())
        }
        return result
    }
}
