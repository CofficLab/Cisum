import Foundation
import Testing
@testable import PluginBookDBView

/// 章节名净化与网格文案策略。
@MainActor
struct BookTrackDisplayPolicyTests {

    // MARK: - chapterDisplayName

    @Test
    func stripsEpisodeIndexPrefixMatchingIndex() {
        let name = BookTrackDisplayPolicy.chapterDisplayName(
            fromFileName: "152_三体1_惊鲲初现[204年] 睚与百尔地球春运",
            episodeIndex: 152
        )
        #expect(name == "三体1 惊鲲初现[204年] 睚与百尔地球春运")
    }

    @Test
    func stripsZeroPrefixForFirstEpisode() {
        let name = BookTrackDisplayPolicy.chapterDisplayName(
            fromFileName: "000-三体-预告片花",
            episodeIndex: 1
        )
        #expect(name == "三体-预告片花")
    }

    @Test
    func stripsZeroBasedPrefix() {
        let name = BookTrackDisplayPolicy.chapterDisplayName(
            fromFileName: "00 - 开场白",
            episodeIndex: 1
        )
        #expect(name == "开场白")
    }

    @Test
    func keepsUnrelatedLeadingNumber() {
        let name = BookTrackDisplayPolicy.chapterDisplayName(
            fromFileName: "2001 太空漫游",
            episodeIndex: 3
        )
        #expect(name == "2001 太空漫游")
    }

    @Test
    func keepsPrefixWhenNumberDoesNotMatchIndex() {
        let name = BookTrackDisplayPolicy.chapterDisplayName(
            fromFileName: "152_序章",
            episodeIndex: 200
        )
        #expect(name == "152 序章")
    }

    @Test
    func keepsPrefixWithoutKnownIndex() {
        let name = BookTrackDisplayPolicy.chapterDisplayName(
            fromFileName: "152_序章",
            episodeIndex: nil
        )
        #expect(name == "152 序章")
    }

    @Test
    func replacesUnderscoresAndCollapsesWhitespace() {
        let name = BookTrackDisplayPolicy.chapterDisplayName(
            fromFileName: "  dark__forest_part  2 ",
            episodeIndex: nil
        )
        #expect(name == "dark forest part 2")
    }

    // MARK: - tileSubtitle

    @Test
    func tileSubtitleUsesEpisodeLabelWhenIndexKnown() {
        let subtitle = BookTrackDisplayPolicy.tileSubtitle(
            episodeIndex: 152,
            episodeCount: 261,
            fallbackCount: 261,
            hasPlaybackState: true
        )
        #expect(subtitle == BookTrackDisplayPolicy.episodeLabel(index: 152, count: 261))
    }

    @Test
    func tileSubtitleFallsBackToTotalWithoutState() {
        let subtitle = BookTrackDisplayPolicy.tileSubtitle(
            episodeIndex: nil,
            episodeCount: nil,
            fallbackCount: 261,
            hasPlaybackState: false
        )
        #expect(subtitle != nil)
    }

    @Test
    func tileSubtitleFallsBackWhenIndexUnknown() {
        let subtitle = BookTrackDisplayPolicy.tileSubtitle(
            episodeIndex: nil,
            episodeCount: 261,
            fallbackCount: 261,
            hasPlaybackState: true
        )
        #expect(subtitle != nil)
    }

    @Test
    func tileSubtitleNilForSingleEpisodeBook() {
        let subtitle = BookTrackDisplayPolicy.tileSubtitle(
            episodeIndex: 1,
            episodeCount: nil,
            fallbackCount: 1,
            hasPlaybackState: true
        )
        #expect(subtitle == nil)
    }

    @Test
    func tileSubtitleNilForEmptyBook() {
        let subtitle = BookTrackDisplayPolicy.tileSubtitle(
            episodeIndex: nil,
            episodeCount: nil,
            fallbackCount: 0,
            hasPlaybackState: false
        )
        #expect(subtitle == nil)
    }

    // MARK: - progressFraction

    @Test
    func fractionIsIndexOverCount() {
        #expect(BookTrackDisplayPolicy.progressFraction(episodeIndex: 2, episodeCount: 3) == 2.0 / 3.0)
    }

    @Test
    func fractionNilForUnknownOrSingle() {
        #expect(BookTrackDisplayPolicy.progressFraction(episodeIndex: nil, episodeCount: 3) == nil)
        #expect(BookTrackDisplayPolicy.progressFraction(episodeIndex: 1, episodeCount: nil) == nil)
        #expect(BookTrackDisplayPolicy.progressFraction(episodeIndex: 1, episodeCount: 1) == nil)
    }

    @Test
    func fractionNilForOutOfRangeIndex() {
        #expect(BookTrackDisplayPolicy.progressFraction(episodeIndex: 0, episodeCount: 3) == nil)
        #expect(BookTrackDisplayPolicy.progressFraction(episodeIndex: 4, episodeCount: 3) == nil)
    }

    // MARK: - timeLabel

    @Test
    func timeLabelFormats() {
        #expect(BookTrackDisplayPolicy.timeLabel(nil) == nil)
        #expect(BookTrackDisplayPolicy.timeLabel(-1) == nil)
        #expect(BookTrackDisplayPolicy.timeLabel(0) == "0:00")
        #expect(BookTrackDisplayPolicy.timeLabel(62) == "1:02")
        #expect(BookTrackDisplayPolicy.timeLabel(3_725) == "1:02:05")
    }

    // MARK: - isCJKDominant

    @Test
    func cjkDominanceDetection() {
        #expect(BookTrackDisplayPolicy.isCJKDominant("三体-广播剧"))
        #expect(BookTrackDisplayPolicy.isCJKDominant("三国 演义"))
        #expect(!BookTrackDisplayPolicy.isCJKDominant("三体 Radio"))
        #expect(!BookTrackDisplayPolicy.isCJKDominant("Dark Forest"))
        #expect(!BookTrackDisplayPolicy.isCJKDominant(""))
    }
}
