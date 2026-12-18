import Foundation
import ProviderBook
import ProviderPlayback
import ProviderScene

/// 「继续收听」置顶卡的数据摘要。
public struct BookContinueSummary: Equatable, Sendable {
    /// 所属书籍 URL。
    public let bookURL: URL
    /// 书籍标题。
    public let bookTitle: String
    /// 章节行文案：已知集数时为「第 X / N 集 · 净化章节名」，否则仅净化章节名。
    public let chapterLabel: String
    /// 当前进度占比（X / N）；单集书或集数未知时为 `nil`。
    public let fraction: Double?
    /// 章节内播放位置（秒）；未知时为 `nil`。
    public let time: TimeInterval?
}

/// 「继续收听」摘要构建策略：把书籍 DTO、播放状态与章节列表拼装为展示摘要。
///
/// 纯函数、不触碰文件系统，便于单元测试。
enum BookContinuePolicy {
    static func makeSummary(
        book: BookDTO,
        state: BookPlaybackStateDTO?,
        preferredTime: TimeInterval?,
        children: [URL]
    ) -> BookContinueSummary? {
        // 章节列表扫不出来时不展示续听卡：位置与占比都不可信。
        guard !children.isEmpty else { return nil }

        let currentURL = state?.currentURL ?? children[0]
        let episodeIndex = children.firstIndex {
            BookPlaybackOrdering.representsSameFile($0, currentURL)
        }.map { $0 + 1 }
        let episodeCount = children.count

        let displayName = BookTrackDisplayPolicy.chapterDisplayName(
            fromFileName: currentURL.deletingPathExtension().lastPathComponent,
            episodeIndex: episodeIndex
        )
        let chapterLabel: String
        if let episodeIndex, episodeCount > 1 {
            chapterLabel = "\(BookTrackDisplayPolicy.episodeLabel(index: episodeIndex, count: episodeCount)) · \(displayName)"
        } else {
            chapterLabel = displayName
        }

        return BookContinueSummary(
            bookURL: book.url,
            bookTitle: book.bookTitle,
            chapterLabel: chapterLabel,
            fraction: BookTrackDisplayPolicy.progressFraction(
                episodeIndex: episodeIndex,
                episodeCount: episodeCount
            ),
            time: state?.time ?? preferredTime
        )
    }

    /// 在书籍列表中定位偏好/资产 URL 所属的书。
    ///
    /// 与 `BookGridViewModel.updateSelectedBook` 的匹配语义一致：
    /// 单文件书精确匹配，其余匹配「URL 落在书根目录内」。
    static func matchedBook(for url: URL, in books: [BookDTO]) -> BookDTO? {
        if let exact = books.first(where: { BookPlaybackOrdering.representsSameFile($0.url, url) }) {
            return exact
        }
        return books.first {
            BookPlaybackOrdering.containsPlayableChild(url, in: $0.url)
        }
    }
}

/// 「继续收听」卡的显示时机策略。
///
/// 卡片占用控制区的载入插槽（会替换状态行与进度行），因此只在
/// 「有声书场景 + 有摘要 + 当前没有在播放/载入」时出现；正在播放时
/// 让位给进度条，载入横幅优先于卡片。
enum BookContinueVisibilityPolicy {
    static func shouldShow(
        summary: BookContinueSummary?,
        scene: AppScene?,
        state: PlaybackStatus
    ) -> Bool {
        guard summary != nil, scene == .audiobooks else { return false }
        switch state {
        case .playing, .loading, .willPlay:
            return false
        case .idle, .paused, .stopped, .failed:
            return true
        }
    }
}
