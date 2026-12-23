import Foundation

/// Finds listed names in a transcript, even when speech recognition wrote other words for them.
nonisolated public struct Names: Sendable {
    /// Often misheard, and never ordinary words when written this way.
    static let common = [
        "ChatGPT", "OpenAI", "Codex", "Claude", "Claude Code", "Anthropic", "DeepSeek", "Gemini", "Qwen", "Mistral",
        "Ollama", "Hugging Face", "GitHub", "GitHub Copilot", "GitLab", "Xcode", "VS Code", "TypeScript",
        "JavaScript", "PostgreSQL", "Kubernetes", "Vercel", "Supabase", "Tailscale", "PyTorch",
        "macOS", "iPhone", "iPad", "AirPods", "MacBook", "YouTube", "TikTok", "WhatsApp",
    ]

    private struct Name: Sendable {
        let written: String
        /// "DeepSeek" is Deep + Seek: speech recognition often splits such names.
        let parts: [String]
        let sound: [Character]
    }

    private let names: [Name]

    public init(_ own: [String]) {
        var seen = Set<String>()
        // Longest first, so "Claude Code" wins over "Claude".
        names = (own + Self.common).filter { seen.insert($0.lowercased()).inserted }
            .map { Name(written: $0, parts: Self.parts(of: $0), sound: Self.sound($0)) }
            .sorted { $0.written.count > $1.written.count }
    }

    /// Writes names as listed where that is safe without knowing the context: other capitals, a split
    /// name ("deep seek"), a name of several parts that sounds exactly the same ("clawed code"), or a word
    /// that was already heard as a name ("ask Cloud about it").
    public func spell(_ text: String) -> String {
        var result = names.reduce(text) { text, name in
            let split = name.parts.map(NSRegularExpression.escapedPattern).joined(separator: "[ -]?")
            return text.replacingOccurrences(
                of: "(?<![\\p{L}\\p{N}])\(split)(?![\\p{L}\\p{N}])", with: NSRegularExpression.escapedTemplate(for: name.written),
                options: [.regularExpression, .caseInsensitive])
        }
        let bySound = Dictionary(
            names.filter { $0.parts.count > 1 && $0.sound.count >= 6 }.map { ($0.sound, $0.written) }, uniquingKeysWith: { first, _ in first })
        // From the end, so earlier positions stay valid. The longest match at a place wins.
        var end = result.endIndex
        for window in Self.windows(in: result).sorted(by: { ($0.range.upperBound, $1.range.lowerBound) > ($1.range.upperBound, $0.range.lowerBound) })
        where window.range.upperBound <= end {
            guard let name = bySound[window.sound] else { continue }
            end = window.range.lowerBound
            if result[window.range] != name { result.replaceSubrange(window.range, with: name) }
        }
        return respell(result)
    }

    /// A lone word with a capital inside a sentence is a name. "Google Cloud" and "the Cloud" are not.
    private func respell(_ text: String) -> String {
        var result = text
        let range = NSRange(text.startIndex..., in: text)
        for match in Self.loneName.matches(in: text, range: range).reversed() {
            guard let word = Range(match.range, in: text) else { continue }
            let (sound, vowels) = (Self.sound(String(text[word])), Self.vowels(String(text[word])))
            let same = names.filter { $0.parts.count == 1 && $0.sound == sound && Self.vowels($0.written) == vowels }
            // Two names that sound alike: leave what was heard.
            if same.count == 1, sound.count > 2 { result.replaceSubrange(word, with: same[0].written) }
        }
        return result
    }

    private static let loneName = try! NSRegularExpression(
        pattern: "(?<=\\b\\p{Ll}[\\p{Ll}'’]{0,20},? )(?<!\\b(?:the|a|an|this|that|my|your|our|their|his|her) )\\p{Lu}\\p{Ll}+\\b(?! \\p{Lu})")

    /// Separates names whose consonants match: "o" for back vowels as in Claude, else "a" or "i".
    private static func vowels(_ word: String) -> String {
        let spoken = word.lowercased().replacingOccurrences(of: "(?<=[^aeiouy])e$", with: "", options: .regularExpression)
        return spoken.split { !"aeiouyw".contains($0) }
            .map { $0.contains { "ouw".contains($0) } ? "o" : $0.contains("a") ? "a" : "i" }.joined()
    }

    /// Names that something in the text sounds like. Whether "cloud" means Claude depends on the
    /// sentence, so the cleanup model decides.
    public func soundingLike(_ text: String) -> [String] {
        let heard = Set(Self.windows(in: text).map(\.sound))
        return names.filter { name in heard.contains { Self.isClose($0, name.sound) } }.map(\.written)
    }

    static func parts(of name: String) -> [String] {
        name.replacingOccurrences(of: "(?<=\\p{Ll})(?=\\p{Lu})|(?<=\\p{Lu})(?=\\p{Lu}\\p{Ll})", with: " ", options: .regularExpression)
            .split { $0 == " " || $0 == "-" }.map(String.init)
    }

    /// Every run of 1 to 3 words with only a space or hyphen between them, and how it sounds.
    private static func windows(in text: String) -> [(range: Range<String.Index>, sound: [Character])] {
        var words: [(range: Range<String.Index>, sound: [Character])] = []
        text.enumerateSubstrings(in: text.startIndex..., options: .byWords) { word, range, _, _ in
            words.append((range, sound(word ?? "")))
        }
        return words.indices.flatMap { first in
            var windows = [words[first]]
            for next in words[(first + 1)...].prefix(2) {
                let (range, sound) = windows[windows.count - 1]
                guard [" ", "-"].contains(text[range.upperBound..<next.range.lowerBound]) else { break }
                windows.append((range.lowerBound..<next.range.upperBound, join(sound, next.sound)))
            }
            return windows
        }
    }

    /// The same sound twice in a row is said once.
    private static func join(_ a: [Character], _ b: [Character]) -> [Character] {
        b.reduce(into: a) { if $0.last != $1 { $0.append($1) } }
    }

    /// A rough English pronunciation: consonant sounds, with "a" for any vowel sound.
    /// "Claude", "cloud" and "clawed" all become KLaD, and "called" becomes KaLD.
    static func sound(_ text: String) -> [Character] {
        parts(of: text).reduce(into: []) { result, part in
            let sounds = rules.reduce(part.lowercased()) { word, rule in
                rule.pattern.stringByReplacingMatches(in: word, range: NSRange(word.startIndex..., in: word), withTemplate: rule.sound)
            }
            result = join(result, sounds.filter { $0.isLetter || $0.isNumber })
        }
    }

    /// Applied in order. Lowercase is spelling, capitals (and "a" for vowels, "0" for "th") are sounds.
    private static let rules: [(pattern: NSRegularExpression, sound: String)] = [
        // "X" alone, or before a consonant as in Xcode, is said "ex".
        ("^x(?![aeiouy])", "eks"),
        ("'s$", "s"), ("(?<=[^aeiouytd])ed$", "d"), ("(?<=[^aeiouy])e$", ""), ("(?<=[^aeiouy])es$", "s"),
        ("tch|ch|sh", "C"), ("ph", "F"), ("th", "0"), ("ck|cq|qu|q", "K"), ("gh(?![aeiouy])", ""), ("^wh", "w"), ("^kn", "n"),
        ("c(?=[eiy])", "S"), ("c", "K"), ("x", "KS"), ("g(?=[eiy])", "J"),
        ("[aeiouy]+[wh]?(?![aeiouy])|[aeiouy]+w(?=e)[aeiouy]*", "a"), ("[aeiouy]+", "a"),
        ("[sz]", "S"), ("[fv]", "F"), ("k", "K"), ("b", "B"), ("d", "D"), ("g", "G"), ("j", "J"), ("l", "L"), ("m", "M"),
        ("n", "N"), ("p", "P"), ("r", "R"), ("t", "T"),
    ].map { (try! NSRegularExpression(pattern: $0.0), $0.1) }

    /// The same sound, or for longer names one sound apart.
    static func isClose(_ a: [Character], _ b: [Character]) -> Bool {
        if a == b { return true }
        guard min(a.count, b.count) >= 6, abs(a.count - b.count) <= 1 else { return false }
        let same = zip(a, b).prefix { $0 == $1 }.count
        let (x, y) = (a.dropFirst(same), b.dropFirst(same))
        return x.dropFirst().elementsEqual(y.dropFirst()) || x.dropFirst().elementsEqual(y) || x.elementsEqual(y.dropFirst())
    }
}
