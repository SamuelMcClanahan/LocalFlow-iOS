import Foundation

/// Turns a language model's cleaned text into deletions from the speaker's own words, so a
/// cleanup can drop a false start or a corrected phrase but never add, swap or reorder a word.
///
/// The model only points at what to remove. Its words must be the transcript's words in order,
/// and every stretch it left out must have a reason: fillers, a repeat of the words right after
/// it, or a phrase the speaker took back ("Tuesday, no wait, Wednesday"). The result is then cut
/// from the transcript itself, so spelling, capitals and numbers stay as the speech model wrote them.
nonisolated enum SpokenCorrections {
    /// The transcript without what `cleaned` left out, or nil when any of it has no reason.
    static func apply(cleaned: String, to original: String) -> String? {
        let words = tokens(in: original)
        let kept = tokens(in: cleaned).map(\.key)
        guard !words.isEmpty, !kept.isEmpty, kept.count <= words.count,
              let deletions = deletions(from: words.map(\.key), keeping: kept) else { return nil }
        return cut(deletions, from: original, words: words)
    }

    /// The parts of `text` a cleanup could change: a dozen words either side of each marker or
    /// repeat, within its sentence. A marker that opens a sentence may take back the one before,
    /// and a bare "Scratch that." is answered by the one after. Nothing else reaches the model,
    /// which is quicker and surer with a few words than with a long sentence.
    static func passages(in text: String) -> [Range<String.Index>] {
        let words = tokens(in: text)
        let keys = words.map(\.key)
        let sentences = sentences(in: text)
        var sentenceStarts: [Int] = []
        for sentence in sentences {
            sentenceStarts.append(words.firstIndex { $0.range.lowerBound >= sentence.lowerBound } ?? words.count)
        }
        var passages: [Range<Int>] = []
        for index in keys.indices {
            guard let length = triggerLength(endingAt: index, in: keys),
                  let sentence = sentenceStarts.lastIndex(where: { $0 <= index }) else { continue }
            let trigger = index + 1 - length
            let start = sentenceStarts[sentence]
            let end = sentence + 1 < sentenceStarts.count ? sentenceStarts[sentence + 1] : keys.count
            var first = max(start, trigger - reach)
            if trigger <= start, sentence > 0 { first = max(sentenceStarts[sentence - 1], trigger - longestScratched) }
            var last = min(end, index + 1 + reach)
            if index + 1 == end, sentence + 1 < sentenceStarts.count {
                last = min(sentence + 2 < sentenceStarts.count ? sentenceStarts[sentence + 2] : keys.count, end + reach)
            }
            if let previous = passages.last, first < previous.upperBound {
                passages[passages.count - 1] = min(previous.lowerBound, first)..<max(previous.upperBound, last)
            } else {
                passages.append(first..<last)
            }
        }
        return passages.map { passage in
            let end = passage.upperBound < words.count ? words[passage.upperBound].range.lowerBound : text.endIndex
            return words[passage.lowerBound].range.lowerBound..<end
        }
    }

    /// How many words either side of a marker the model sees.
    private static let reach = 12

    /// The marker or the second half of a repeat that ends at `index`.
    private static func triggerLength(endingAt index: Int, in keys: [String]) -> Int? {
        if let marker = markerLength(endingAt: index, in: keys) { return marker }
        return (1...3).first { length in
            guard index + 1 >= 2 * length else { return false }
            let repeated = Array(keys[(index + 1 - length)...index])
            return isStutter(repeated) && keys[(index + 1 - 2 * length)..<(index + 1 - length)].elementsEqual(repeated)
        }
    }

    /// Runs up to a ".", "!" or "?" before a space, or a line break; "3.5" and "a.m" stay whole.
    private static func sentences(in text: String) -> [Range<String.Index>] {
        var result: [Range<String.Index>] = []
        var start = text.startIndex
        var index = text.startIndex
        while index < text.endIndex {
            let next = text.index(after: index)
            let ends = text[index].isNewline
                || (".!?".contains(text[index]) && (next == text.endIndex || text[next].isWhitespace))
            if ends {
                result.append(start..<next)
                start = next
            }
            index = next
        }
        if start < text.endIndex { result.append(start..<text.endIndex) }
        return result
    }

    // MARK: Reasons

    private static let fillers: Set<String> = ["um", "umm", "uh", "uhh", "er", "erm", "ah", "hmm", "mm"]
    private static let fillerPhrases: [[String]] = [["you", "know"], ["i", "mean"]]

    /// What a speaker says on taking something back.
    private static let markers: [[String]] = [
        ["no", "wait"], ["oh", "wait"], ["wait", "no"], ["wait"], ["no"], ["actually", "no"], ["no", "actually"],
        ["actually"], ["scratch", "that"], ["strike", "that"], ["i", "mean"], ["i", "meant"],
        ["sorry"], ["i'm", "sorry"], ["or", "rather"], ["rather"], ["correction"], ["never", "mind"],
    ]
    /// What may follow a marker before the corrected words.
    private static let bridges: [[String]] = [
        ["make", "that"], ["make", "it"], ["let's", "make", "it"], ["let's", "say"], ["i", "mean"], ["i", "meant"],
        ["it's"], ["that's"], ["not", "that"],
    ]
    private static let negations: Set<String> = [
        "not", "no", "never", "none", "nothing", "nobody", "neither", "nor", "cannot", "without",
    ]
    /// The longest phrase a marker may take back; "scratch that" may take back a sentence.
    private static let longestTakenBack = 8
    private static let longestScratched = 30

    /// Whether `keys[start..<end]` may go, given the words that stay after it.
    private static func hasReason(_ start: Int, _ end: Int, in keys: [String]) -> Bool {
        let run = Array(keys[start..<end])
        if isFiller(run) { return true }
        let spoken = run.filter { !fillers.contains($0) }
        // A stutter: the same words again right after.
        if end + spoken.count <= keys.count, isStutter(spoken), Array(keys[end..<(end + spoken.count)]) == spoken { return true }
        return takesBack(spoken, atEnd: end == keys.count)
    }

    /// One word said twice is a slip only for little words: "very very good" and "that that" are meant.
    private static func isStutter(_ run: [String]) -> Bool {
        run.count > 1 || run.first.map(slips.contains) == true
    }

    private static let slips: Set<String> = [
        "a", "an", "the", "i", "you", "we", "he", "she", "they", "it", "my", "your", "our", "their", "this",
        "to", "of", "in", "on", "at", "for", "from", "with", "and", "but", "or", "if", "as", "by",
        "is", "are", "was", "were", "will", "would", "can", "could", "should", "i'm", "it's", "we're",
    ]

    private static func isFiller(_ run: [String]) -> Bool {
        var index = 0
        while index < run.count {
            if fillers.contains(run[index]) { index += 1; continue }
            guard let phrase = fillerPhrases.first(where: { run[index...].starts(with: $0) }) else { return false }
            index += phrase.count
        }
        return true
    }

    /// "Tuesday no wait", "Friday actually make that": taken-back words, a marker, maybe a bridge.
    private static func takesBack(_ run: [String], atEnd: Bool) -> Bool {
        var ends = [run.count]
        for bridge in bridges where run.count > bridge.count && run.suffix(bridge.count).elementsEqual(bridge) {
            ends.append(run.count - bridge.count)
        }
        for end in ends {
            for marker in markers where end >= marker.count && run[..<end].suffix(marker.count).elementsEqual(marker) {
                let scratches = marker.last == "that" || marker == ["never", "mind"]
                let takenBack = run[..<(end - marker.count)]
                guard !takenBack.isEmpty, takenBack.count <= (scratches ? longestScratched : longestTakenBack) else { continue }
                // Nothing replaces the words at the end of a dictation, unless they were scratched.
                if atEnd, !scratches { continue }
                // Dropping a "not" turns the meaning around: only an explicit "scratch that" may.
                if !scratches, takenBack.contains(where: { negations.contains($0) || $0.hasSuffix("n't") }) { continue }
                return true
            }
        }
        return false
    }

    private static func markerLength(endingAt index: Int, in keys: [String]) -> Int? {
        // The longest one: "no wait" rather than "wait".
        markers.filter { index + 1 >= $0.count && keys[(index + 1 - $0.count)...index].elementsEqual($0) }.map(\.count).max()
    }

    // MARK: Alignment

    /// The ranges to drop so that exactly `kept` stays, each with a reason; the fewest there are.
    private static func deletions(from keys: [String], keeping kept: [String]) -> [Range<Int>]? {
        // From word `at` with `k` words kept so far.
        var memo: [Int: [Range<Int>]?] = [:]
        func solve(_ at: Int, _ k: Int) -> [Range<Int>]? {
            if at == keys.count { return k == kept.count ? [] : nil }
            guard keys.count - at >= kept.count - k else { return nil }
            let id = at * (kept.count + 1) + k
            if let known = memo[id] { return known }
            var best: [Range<Int>]?
            if k < kept.count, keys[at] == kept[k] { best = solve(at + 1, k + 1) }
            for end in stride(from: at + 1, through: min(keys.count, at + longestScratched + 4), by: 1) {
                // A word right after the dropped ones has to stay (or the text ends there).
                guard end == keys.count ? k == kept.count : (k < kept.count && keys[end] == kept[k]),
                      hasReason(at, end, in: keys) else { continue }
                let rest = end == keys.count ? [] : solve(end + 1, k + 1)
                if let rest, best == nil || rest.count + 1 < (best?.count ?? 0) { best = [at..<end] + rest }
            }
            memo[id] = .some(best)
            return best
        }
        return solve(0, 0)
    }

    // MARK: Text

    private struct Token {
        let key: String
        let range: Range<String.Index>
    }

    private static func tokens(in text: String) -> [Token] {
        var result: [Token] = []
        var start: String.Index?
        func close(_ end: String.Index) {
            guard let from = start else { return }
            start = nil
            let key = text[from..<end].lowercased().replacingOccurrences(of: "’", with: "'")
                .trimmingCharacters(in: CharacterSet(charactersIn: "'"))
            if !key.isEmpty { result.append(Token(key: key == "ok" ? "okay" : key, range: from..<end)) }
        }
        for index in text.indices {
            let character = text[index]
            if character.isLetter || character.isNumber || ((character == "'" || character == "’") && start != nil) {
                if start == nil { start = index }
            } else {
                close(index)
            }
        }
        close(text.endIndex)
        return result
    }

    private static func cut(_ deletions: [Range<Int>], from text: String, words: [Token]) -> String {
        var result = ""
        var from = text.startIndex
        var asks = false
        for deletion in deletions {
            let start = words[deletion.lowerBound].range.lowerBound
            result += text[from..<start]
            if deletion.upperBound == words.count {
                // The end went: keep the last sentence's own ending.
                result = result.trimmingCharacters(in: CharacterSet(charactersIn: " ,;-–—"))
                from = text.endIndex
            } else {
                let next = words[deletion.upperBound].range.lowerBound
                let dropped = text[start..<next]
                asks = asks || dropped.contains("?")
                let startsSentence = deletion.lowerBound == 0 || result.trimmingCharacters(in: .whitespaces).last.map { ".!?\n".contains($0) } == true
                from = next
                if startsSentence, text[start].isUppercase, let first = text[next...].first, first.isLowercase {
                    result += first.uppercased()
                    from = text.index(after: next)
                }
            }
        }
        var rest = String(text[from...])
        // "by Friday? Actually, make that Thursday." is still a question.
        if asks, let stop = rest.firstIndex(where: { ".!?".contains($0) }), rest[stop] == "." {
            rest.replaceSubrange(stop...stop, with: "?")
        }
        return result + rest
    }
}
