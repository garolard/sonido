import Foundation

/// Reads LRC: `[mm:ss.xx]` or `[mm:ss.xxx]` line times (several per line repeat it), enhanced
/// `<mm:ss.xxx>word` times with a trailing tag for the line's end, `[offset:±ms]`, metadata tags
/// (ignored), empty timed lines as instrumental gaps and `(…)` lines as backing vocals. Text with
/// no times is plain lyrics.
public enum LRCParser {
    /// Gaps shorter than this aren't shown as dots (the previous line stays current).
    public static let minimumGap: TimeInterval = 3
    /// How long the last line lasts when nothing says when it ends.
    static let lastLineLength: TimeInterval = 5

    public static func parse(_ text: String) -> Lyrics {
        var offset: TimeInterval = 0
        var timed: [Entry] = []
        var plain: [String] = []

        for raw in text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            var rest = Substring(line)
            var times: [TimeInterval] = []
            var isMetadata = false
            while rest.hasPrefix("["), let close = rest.firstIndex(of: "]") {
                let tag = rest[rest.index(after: rest.startIndex)..<close]
                if let time = parseTime(tag) {
                    times.append(time)
                } else if tag.lowercased().hasPrefix("offset:") {
                    offset = (Double(tag.dropFirst("offset:".count).trimmingCharacters(in: .whitespaces)) ?? 0) / 1000
                    isMetadata = true
                } else if tag.contains(":") {
                    isMetadata = true  // [ti:…], [ar:…], [length:…]
                } else {
                    break
                }
                rest = rest[rest.index(after: close)...]
            }
            if times.isEmpty {
                if !isMetadata { plain.append(line) }
                continue
            }
            let (text, words, end) = parseWords(rest)
            for time in times {
                // A repeated line's words keep their timing relative to the line.
                let shift = time - (words.first?.start ?? time)
                let shifted = times.count > 1 ? words.map { LyricWord(start: $0.start + shift, text: $0.text) } : words
                timed.append(Entry(start: time, text: text, words: shifted, end: end.map { $0 + (times.count > 1 ? shift : 0) }))
            }
        }

        guard !timed.isEmpty else {
            let lines = trimmedBlankEdges(plain).enumerated().map { LyricLine(id: $0, start: 0, end: 0, text: $1) }
            return Lyrics(kind: .plain, lines: lines)
        }
        let entries = timed.map { $0.shifted(by: -offset) }.sorted { $0.start < $1.start }
        let hasWords = entries.contains { !$0.words.isEmpty }
        return Lyrics(kind: hasWords ? .wordSynced : .lineSynced, lines: buildLines(entries))
    }

    // MARK: Building lines

    private struct Entry {
        var start: TimeInterval
        var text: String
        var words: [LyricWord]
        var end: TimeInterval?

        func shifted(by delta: TimeInterval) -> Entry {
            Entry(
                start: start + delta, text: text, words: words.map { LyricWord(start: $0.start + delta, text: $0.text) },
                end: end.map { $0 + delta })
        }

        var isBacking: Bool { text.hasPrefix("(") && text.hasSuffix(")") }
    }

    private static func buildLines(_ entries: [Entry]) -> [LyricLine] {
        struct Draft {
            var entry: Entry
            var end: TimeInterval
            var backing: [LyricLine] = []
            var isBacking = false
        }
        var drafts: [Draft] = []
        for (index, entry) in entries.enumerated() {
            let nextStart = index + 1 < entries.count ? entries[index + 1].start : nil
            let end = entry.end ?? nextStart ?? (entry.start + lastLineLength)
            if entry.isBacking, let main = drafts.lastIndex(where: { !$0.entry.text.isEmpty && !$0.isBacking }),
                entry.start < drafts[main].end
            {
                let line = LyricLine(id: 0, start: entry.start, end: end, text: entry.text, words: entry.words, isBacking: true)
                drafts[main].backing.append(line)
                drafts[main].end = max(drafts[main].end, end)
                continue
            }
            drafts.append(Draft(entry: entry, end: end, isBacking: entry.isBacking))
        }

        // Gaps: explicit ones (empty timed lines) last until the next line; drop the short ones and
        // trailing ones; add one before the first line when it starts late.
        var result: [Draft] = []
        for (index, draft) in drafts.enumerated() {
            guard draft.entry.text.isEmpty else {
                result.append(draft)
                continue
            }
            guard index + 1 < drafts.count else { continue }  // nothing after it
            let nextStart = drafts[index + 1].entry.start
            if nextStart - draft.entry.start >= minimumGap {
                result.append(Draft(entry: draft.entry, end: nextStart))
            }
        }
        if let first = result.first, first.entry.start >= minimumGap, !first.entry.text.isEmpty {
            result.insert(Draft(entry: Entry(start: 0, text: "", words: []), end: first.entry.start), at: 0)
        }
        return result.enumerated().map { id, draft in
            LyricLine(
                id: id, start: draft.entry.start, end: draft.end, text: draft.entry.text, words: draft.entry.words,
                backing: draft.backing, isBacking: draft.isBacking)
        }
    }

    // MARK: Tokens

    /// `mm:ss`, `mm:ss.xx` or `mm:ss.xxx` (also `h:mm:ss.xx`).
    static func parseTime(_ tag: Substring) -> TimeInterval? {
        let parts = tag.split(separator: ":")
        guard (2...3).contains(parts.count), parts.allSatisfy({ !$0.isEmpty }) else { return nil }
        guard let seconds = Double(parts.last!), seconds >= 0, seconds < 60 else { return nil }
        var total = seconds
        var multiplier: Double = 60
        for part in parts.dropLast().reversed() {
            guard let value = Int(part), value >= 0 else { return nil }
            total += Double(value) * multiplier
            multiplier *= 60
        }
        return total
    }

    /// Splits `<t>word <t>word<t>` into words; a trailing tag with no text is the line's end.
    private static func parseWords(_ text: Substring) -> (text: String, words: [LyricWord], end: TimeInterval?) {
        guard text.contains("<") else { return (text.trimmingCharacters(in: .whitespaces), [], nil) }
        var words: [LyricWord] = []
        var end: TimeInterval?
        var rest = text
        var prefix = ""
        while let open = rest.firstIndex(of: "<") {
            if words.isEmpty { prefix += rest[..<open] }
            guard let close = rest[open...].firstIndex(of: ">"), let time = parseTime(rest[rest.index(after: open)..<close])
            else { break }
            rest = rest[rest.index(after: close)...]
            let nextOpen = rest.firstIndex(of: "<") ?? rest.endIndex
            let word = rest[..<nextOpen].trimmingCharacters(in: .whitespaces)
            if word.isEmpty {
                end = time
            } else {
                words.append(LyricWord(start: time, text: word))
            }
            rest = rest[nextOpen...]
        }
        let leading = prefix.trimmingCharacters(in: .whitespaces)
        if !leading.isEmpty, let first = words.first {
            let separator = leading.hasSuffix("(") ? "" : " "
            words[0] = LyricWord(start: first.start, text: leading + separator + first.text)
        }
        // An outer closing parenthesis after the end tag belongs to the last sung word.
        if words.count > 1, words.first?.text.hasPrefix("(") == true, words.last?.text == ")" {
            end = words.removeLast().start
            let last = words.removeLast()
            words.append(LyricWord(start: last.start, text: last.text + ")"))
        }
        return (words.map(\.text).joined(separator: " "), words, end)
    }

    private static func trimmedBlankEdges(_ lines: [String]) -> [String] {
        var lines = lines
        while lines.first?.isEmpty == true { lines.removeFirst() }
        while lines.last?.isEmpty == true { lines.removeLast() }
        return lines
    }
}
