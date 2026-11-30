import Foundation
import Testing
@testable import SonidoKit

@Suite("Lyrics")
struct LyricsTests {
    /// The user's own track: an automatic enhanced-LRC draft with millisecond times and gaps.
    static func studentDiscount() throws -> Lyrics {
        LRCParser.parse(String(decoding: try Fixture.data("lyrics-student-discount", extension: "lrc"), as: UTF8.self))
    }

    @Test func realEnhancedFileIsWordSynced() throws {
        let lyrics = try Self.studentDiscount()
        #expect(lyrics.kind == .wordSynced)
        let sung = lyrics.lines.filter { !$0.isGap }
        #expect(sung.count == 61)
        #expect(sung.reduce(0) { $0 + $1.words.count } == 386)
        let first = try #require(sung.first)
        #expect(first.text == "Bangkok... last night before the flight.")
        #expect(first.words.map(\.text) == ["Bangkok...", "last", "night", "before", "the", "flight."])
        #expect(abs(first.start - 4.74) < 0.0001)
        #expect(abs(first.end - 12.561) < 0.0001)  // its own end tag, not the next line
        #expect(lyrics.lines.map(\.start) == lyrics.lines.map(\.start).sorted())
        #expect(lyrics.lines.map(\.id) == Array(lyrics.lines.indices))
    }

    @Test func gapsKeepTheLongOnesOnly() throws {
        let gaps = try Self.studentDiscount().lines.filter(\.isGap)
        // 0–4.74 (song starts late), 12.561–37.2, 1:35.599–1:39.1, 2:51–2:55.28. The 2.9 s and
        // 2.0 s pauses and the trailing empty line aren't gaps.
        #expect(gaps.map { ($0.start * 1000).rounded() } == [0, 12561, 95599, 171000])
        #expect(gaps.map { ($0.end * 1000).rounded() } == [4740, 37200, 99100, 175280])
    }

    @Test func positionAndWordFill() throws {
        let lyrics = try Self.studentDiscount()
        let index = try #require(lyrics.lineIndex(at: 38.0))
        let line = lyrics.lines[index]
        #expect(line.text.hasPrefix("Last night in Bangkok"))
        let fill = line.fill(at: 38.0)  // "Bangkok," started at 37.94, "bags" at 38.36
        #expect(fill.sung == 3)
        #expect(abs(fill.progress - 0.06 / 0.42) < 0.001)

        #expect(lyrics.lines[try #require(lyrics.lineIndex(at: 20))].isGap)
        #expect(lyrics.lineIndex(at: -1) == nil)
    }

    @Test func wordFillIsCappedAcrossPauses() throws {
        let lyrics = try Self.studentDiscount()
        let line = lyrics.lines[try #require(lyrics.lineIndex(at: 73))]  // "Ooh, what's it for?"
        #expect(line.words.first?.text == "Ooh,")
        // "Ooh," starts at 1:12.337 and the next word at 1:14.680: the fill stops after 1.5 s.
        #expect(line.fill(at: 72.337 + 1.4).sung == 0)
        #expect(line.fill(at: 72.337 + 1.6) == (1, 0))
    }

    @Test func centisecondsRepeatsAndOffset() {
        let lyrics = LRCParser.parse(
            """
            [ar:Someone]
            [offset:500]
            [00:01.00]Hello
            [00:05.50][00:20.25]Chorus line
            [00:10.00]Verse
            [xx:yy]not a line
            """)
        #expect(lyrics.kind == .lineSynced)
        #expect(lyrics.lines.map(\.text) == ["Hello", "Chorus line", "Verse", "Chorus line"])
        #expect(lyrics.lines.map(\.start) == [0.5, 5.0, 9.5, 19.75])  // +500 ms shows lyrics sooner
        #expect(lyrics.lines[0].end == 5.0)  // until the next line
    }

    @Test func parenthesisedLinesAreBackingVocals() {
        let lyrics = LRCParser.parse(
            """
            [00:10.000]<00:10.000>Ooh, <00:11.000>Bangkok <00:12.000>night<00:13.000>
            [00:12.500]<00:12.500>(Bangkok <00:13.000>night)<00:14.000>
            [00:15.000]<00:15.000>Neon <00:15.500>eyes<00:16.000>
            [00:30.000](All alone)
            """)
        let main = lyrics.lines.filter { !$0.isGap }
        #expect(main.map(\.text) == ["Ooh, Bangkok night", "Neon eyes", "(All alone)"])
        #expect(main[0].backing.map(\.text) == ["(Bangkok night)"])
        #expect(main[0].backing.first?.words.count == 2)
        #expect(main[0].end == 14)  // stays current while its backing vocal sings
        #expect(main[2].isBacking)  // nothing to hang off: its own small line
    }

    @Test func parenthesesCanWrapEnhancedTimeTags() throws {
        let lyrics = LRCParser.parse("[00:01.00](<00:01.00>Bangkok <00:02.00>night<00:03.00>)")
        let response = try #require(lyrics.lines.first)
        #expect(response.isBacking)
        #expect(response.text == "(Bangkok night)")
        #expect(response.words.map(\.text) == ["(Bangkok", "night)"])
        #expect(response.words.map(\.start) == [1, 2])
        #expect(response.end == 3)
    }

    @Test func studentDiscountChorusResponsesAreMarkedAsBacking() throws {
        let responses = try Self.studentDiscount().lines.filter(\.isBacking)
        #expect(responses.filter { $0.text == "(Bangkok night)" }.count == 4)
        #expect(responses.filter { $0.text == "(What's it for?)" }.count == 2)
    }

    @Test func plainTextHasNoTimes() {
        let lyrics = LRCParser.parse("\nLine one\nLine two\n\nLine three\n")
        #expect(lyrics.kind == .plain)
        #expect(lyrics.lines.map(\.text) == ["Line one", "Line two", "", "Line three"])
        #expect(lyrics.lineIndex(at: 3) == nil)
    }

    @Test func timeTags() {
        #expect(LRCParser.parseTime("01:02.5") == 62.5)
        #expect(LRCParser.parseTime("00:04.740") == 4.74)
        #expect(LRCParser.parseTime("1:00:00.00") == 3600)
        #expect(LRCParser.parseTime("ti:Song") == nil)
        #expect(LRCParser.parseTime("00:61.00") == nil)
    }
}
