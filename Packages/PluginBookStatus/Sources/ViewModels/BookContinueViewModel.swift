import Foundation
import ProviderBook
import ProviderPlayback
import ProviderScene

/// 「继续收听」卡的状态容器。
///
/// 从书库偏好 `currentBookURL` 定位在听书籍，读取该书播放状态、章节列表与
/// 时间偏好拼装摘要；点按续播时按存档位置恢复播放。可见性由
/// `BookContinueVisibilityPolicy` 决定，变化后写入 `isVisible` 驱动插槽激活。
@MainActor
final class BookContinueViewModel: ObservableObject {
    @Published private(set) var summary: BookContinueSummary?
    @Published private(set) var isVisible = false

    /// 章节扫描器。生产路径用缓存加载器；测试可注入假实现。
    var playableChildrenLoader: @Sendable (URL) async -> [URL] = {
        await BookContinueChildrenLoader.load(for: $0)
    }

    private weak var playback: (any BookLoadingPlaybackCapability)?
    private weak var library: (any BookLoadingLibraryCapability)?
    private var currentScene: AppScene?
    private var playbackState: PlaybackStatus
    private var summaryTask: Task<Void, Never>?
    private var summaryGeneration = 0
    private var resumeGeneration = 0

    init(
        playback: (any BookLoadingPlaybackCapability)?,
        scene: AppScene?,
        library: (any BookLoadingLibraryCapability)?
    ) {
        self.playback = playback
        self.library = library
        self.currentScene = scene
        self.playbackState = playback?.state ?? .idle
        refreshVisibility()
        reloadSummary()
    }

    // MARK: - Events

    func handleSceneChanged(_ scene: AppScene?) {
        currentScene = scene
        refreshVisibility()
        if scene == .audiobooks {
            reloadSummary()
        }
    }

    func handlePlaybackStateChanged(_ state: PlaybackStatus) {
        playbackState = state
        refreshVisibility()
    }

    func handleAssetChanged(_ url: URL?) {
        reloadSummary()
    }

    func handleLibraryEvent(_ event: BookStatusLibraryEvent) {
        switch event {
        case .librarySyncing:
            break
        case .librarySynced, .librarySyncFailed, .libraryChanged, .libraryDeleted:
            BookContinueChildrenLoader.invalidateCache()
            reloadSummary()
        case .playbackStateChanged:
            reloadSummary()
        }
    }

    func stop() {
        summaryTask?.cancel()
        summaryTask = nil
    }

    // MARK: - Summary

    /// 重新拉取「继续收听」摘要；生成号防止并发乱序覆盖。
    func reloadSummary() {
        summaryGeneration += 1
        let generation = summaryGeneration
        summaryTask?.cancel()
        summaryTask = Task { @MainActor [weak self] in
            await self?.updateSummary(generation: generation)
        }
    }

    private func updateSummary(generation: Int) async {
        guard let library else {
            applySummary(nil, generation: generation)
            return
        }

        let books = await library.books()
        guard let preferredURL = library.currentBookURL(),
              let book = BookContinuePolicy.matchedBook(for: preferredURL, in: books) else {
            applySummary(nil, generation: generation)
            return
        }

        let state = await library.playbackState(for: book.url)
        let children = await playableChildrenLoader(book.url)
        let preferredTime = library.currentBookTime()

        guard generation == summaryGeneration else { return }
        summary = BookContinuePolicy.makeSummary(
            book: book,
            state: state,
            preferredTime: preferredTime,
            children: children
        )
        refreshVisibility()
    }

    private func applySummary(_ summary: BookContinueSummary?, generation: Int) {
        guard generation == summaryGeneration else { return }
        self.summary = summary
        refreshVisibility()
    }

    private func refreshVisibility() {
        let visible = BookContinueVisibilityPolicy.shouldShow(
            summary: summary,
            scene: currentScene,
            state: playbackState
        )
        if isVisible != visible {
            isVisible = visible
        }
    }

    // MARK: - Resume

    /// 点按「继续收听」卡：定位偏好书籍，按存档章节与位置续播。
    func handleContinueTap() {
        guard let summary, let library, let playback else { return }
        resumeGeneration += 1
        let generation = resumeGeneration
        let requestedBookURL = summary.bookURL

        Task { @MainActor [weak self] in
            guard let self else { return }
            let books = await library.books()
            guard generation == self.resumeGeneration,
                  let book = BookContinuePolicy.matchedBook(for: requestedBookURL, in: books) else {
                return
            }

            let bookState = await library.playbackState(for: book.url)
            let preferredURL = library.currentBookURL()
            let preferredTime = library.currentBookTime()
            let children = await self.playableChildrenLoader(book.url)

            guard generation == self.resumeGeneration else { return }

            if let savedURL = bookState?.currentURL,
               let savedTime = bookState?.time,
               self.isPlayableSavedURL(savedURL, in: book) {
                await playback.play(savedURL, startTime: savedTime)
                return
            }

            if let savedURL = preferredURL,
               let savedTime = preferredTime,
               self.isPlayableSavedURL(savedURL, in: book) {
                await playback.play(savedURL, startTime: savedTime)
                return
            }

            if let first = children.first {
                await playback.play(first, startTime: nil)
            } else if self.isPlayableSavedURL(book.url, in: book) {
                await playback.play(book.url, startTime: nil)
            }
        }
    }

    /// 存档章节是否仍可播放：只认磁盘现状，不认章节缓存。
    private func isPlayableSavedURL(_ savedURL: URL, in book: BookDTO) -> Bool {
        if BookPlaybackOrdering.representsSameFile(book.url, savedURL) {
            return FileManager.default.fileExists(atPath: savedURL.path)
                && BookPluginInfo.supportedExtensions.contains(savedURL.pathExtension.lowercased())
        }
        return BookPlaybackOrdering.containsPlayableChild(savedURL, in: book.url)
    }
}
