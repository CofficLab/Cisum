import ProviderToast
import Foundation
import MagicKit
import MagicPlayMan
import OSLog
import ProviderBook
import ProviderPlayback
import ProviderPlayback
import ProviderScene
import SwiftUI

/// 书籍播放控制的集中状态容器（迁移 Phase 5）。
///
/// 持有播放订阅、代际保护与场景激活状态，统一处理上一章/下一章、
/// 删除恢复、章节缓存失效与存储重置；取代原 `BookControlRootView`
/// 内的全部 `@State` 与事件 handler。由 `BookControlButtonsPlugin` 入口持有。
///
/// ViewModel 不直接持有 Kernel：外部播放状态由 `BookControlObserver` 回写，
/// 播放操作直接调用 `PlaybackProviding`。
@MainActor
final class BookControlViewModel: ObservableObject, SuperLog {
    nonisolated static let verbose = false
    private static let log = Logger(subsystem: "com.yueyi.cisum", category: "BookControl")
    private static let tag = "⏭️"

    /// 播放、书库与提示能力（Capabilities 目录收窄），`weak` 持有。
    private weak var playback: (any BookControlPlaybackCapability)?
    private weak var library: (any BookControlLibraryCapability)?
    @Published private(set) var isPlaying = false
    /// 载入等待中：播放按钮暂时不可用，避免在下载/连接阶段切换播放态。
    @Published private(set) var isLoading = false
    /// 当前书籍的章节列表（章节选择弹层渲染用，按播放顺序排序）。
    @Published private(set) var chapters: [URL] = []
    /// 章节列表扫描中。
    @Published private(set) var isChapterListLoading = false
    /// 当前播放章节；章节列表据此高亮。
    @Published private(set) var currentChapterURL: URL?
    /// 章节列表所属的书籍根目录；`nil` 表示尚未打开过章节列表。
    @Published private(set) var chapterListRoot: URL?
    private weak var toast: (any BookControlToastCapability)?
    private var controlGeneration = 0
    private var currentScene: AppScene?
    private let targetScene: AppScene
    /// 本 VM 所在窗口标识，错误面板据此只在来源窗口显示。
    private var sourceWindowID: String?

    /// 由视图层根据窗口环境更新来源窗口标识。
    func setSourceWindowID(_ windowID: String?) {
        sourceWindowID = windowID
    }

    init(
        targetScene: AppScene,
        playback: (any BookControlPlaybackCapability)?,
        library: (any BookControlLibraryCapability)? = nil,
        toast: (any BookControlToastCapability)? = nil
    ) {
        self.targetScene = targetScene
        self.playback = playback
        self.library = library
        self.toast = toast
        if let playback {
            isPlaying = playback.isPlaying
            isLoading = playback.isLoading
            currentChapterURL = playback.currentURL
        }
    }

    var shouldActivateControl: Bool {
        currentScene == targetScene
    }

    /// 重新绑定能力。
    ///
    /// 控制按钮视图可能早于 `onReady` 就被贡献出去，那时入口只能先给出
    /// 「能力可能缺失」的临时实例；Provider 就绪后必须把能力绑回同一个实例，
    /// 否则按钮永远拿不到播放与书库能力。
    func bind(
        playback: (any BookControlPlaybackCapability)?,
        library: (any BookControlLibraryCapability)?,
        toast: (any BookControlToastCapability)?
    ) {
        self.playback = playback
        self.library = library
        self.toast = toast
        if let playback {
            isPlaying = playback.isPlaying
            isLoading = playback.isLoading
            currentChapterURL = playback.currentURL
        }
    }

    // MARK: - Scene activation

    func handleSceneChange(_ sceneValue: AppScene?) {
        currentScene = sceneValue
        if sceneValue == targetScene {
            activateControl()
        } else {
            deactivateControl()
        }
    }

    func applyStateChanged(_ state: PlaybackStatus) {
        isPlaying = state == .playing
        isLoading = state.isLoading
    }

    func applyAssetChanged(_ url: URL?) {
        currentChapterURL = url
    }

    func toggle() {
        guard !isLoading else { return }
        guard let playback else {
            reportUnavailable(operation: "toggle playback")
            return
        }
        playback.toggle()
    }

    func previous() {
        if Self.verbose {
            Self.log.debug("\(Self.tag)⏮️ Previous chapter button tapped")
        }
        guard let asset = playback?.currentURL else {
            reportUnavailable(operation: "play previous chapter", message: String(localized: "There is no current audiobook chapter.", bundle: .module))
            return
        }
        handlePreviousRequested(asset)
    }

    func next() {
        if Self.verbose {
            Self.log.debug("\(Self.tag)⏭️ Next chapter button tapped")
        }
        guard let asset = playback?.currentURL else {
            reportUnavailable(operation: "play next chapter", message: String(localized: "There is no current audiobook chapter.", bundle: .module))
            return
        }
        handleNextRequested(asset)
    }

    private func activateControl() {
        guard shouldActivateControl else {
            if Self.verbose {
                Self.log.debug("\(Self.tag) Skipping audiobook playback controls: current scene is not Books")
            }
            return
        }

        guard let playback else { return }

        // 有声书不提供播放模式切换；置为顺序播放，避免从音乐继承的
        // 循环/随机模式影响章节导航。
        if playback.playMode != .sequence {
            playback.setPlayMode(.sequence)
        }
    }

    private func deactivateControl() {
        controlGeneration = BookControlPlaybackRequestPolicy.generationAfterDeactivation(controlGeneration)
        BookControlChapterCache.removeAll()
        isChapterListLoading = false
    }

    // MARK: - Navigation

    func handlePreviousRequested(_ asset: URL) {
        guard shouldActivateControl, let playback else { return }

        if Self.verbose {
            Self.log.debug("\(Self.tag)⏮️ Previous chapter requested")
        }

        let bookDisk = library?.bookDisk
        guard BookControlPlaybackRequestPolicy.shouldNavigateBookAsset(asset, bookDisk: bookDisk) else {
            return
        }

        let root = BookControlBookRootResolver.bookRoot(containing: asset, bookDisk: bookDisk)
        let playMode = playback.playMode
        let generation = controlGeneration
        Task {
            let prev = await Self.adjacentAssetLoadingChapters(
                in: root,
                current: asset,
                offset: -1,
                playMode: playMode
            )

            if let prev {
                guard BookControlPlaybackRequestPolicy.shouldApplyNavigationResult(
                    requestedAsset: asset,
                    currentAsset: playback.currentURL,
                    isSceneActive: shouldActivateControl,
                    currentGeneration: controlGeneration,
                    requestGeneration: generation
                ) else { return }
                await playback.play(prev, startTime: nil)
                if Self.verbose {
                    Self.log.debug("\(Self.tag)✅ Playing previous chapter: \(prev.lastPathComponent)")
                }
            } else {
                Self.log.error("\(Self.tag) No previous chapter")
                presentError(title: String(localized: "Cannot play previous chapter", bundle: .module), message: String(localized: "No previous chapter is available.", bundle: .module))
            }
        }
    }

    func handleNextRequested(_ asset: URL) {
        guard shouldActivateControl, let playback else { return }

        if Self.verbose {
            Self.log.debug("\(Self.tag)⏭️ Next chapter requested")
        }

        let bookDisk = library?.bookDisk
        guard BookControlPlaybackRequestPolicy.shouldNavigateBookAsset(asset, bookDisk: bookDisk) else {
            return
        }

        let root = BookControlBookRootResolver.bookRoot(containing: asset, bookDisk: bookDisk)
        let playMode = playback.playMode
        let generation = controlGeneration
        Task {
            let next = await Self.adjacentAssetLoadingChapters(
                in: root,
                current: asset,
                offset: 1,
                playMode: playMode
            )

            if let next {
                guard BookControlPlaybackRequestPolicy.shouldApplyNavigationResult(
                    requestedAsset: asset,
                    currentAsset: playback.currentURL,
                    isSceneActive: shouldActivateControl,
                    currentGeneration: controlGeneration,
                    requestGeneration: generation
                ) else { return }
                await playback.play(next, startTime: nil)
                if Self.verbose {
                    Self.log.debug("\(Self.tag)✅ Playing next chapter: \(next.lastPathComponent)")
                }
            } else {
                Self.log.error("\(Self.tag) No next chapter")
                presentError(title: String(localized: "Cannot play next chapter", bundle: .module), message: String(localized: "No next chapter is available.", bundle: .module))
            }
        }
    }

    static func adjacentAssetLoadingChapters(
        in root: URL,
        current asset: URL,
        offset: Int,
        playMode: PlaybackMode
    ) async -> URL? {
        let chapters = await loadedChapters(in: root)

        return BookControlChapterLoader.adjacentAsset(
            in: chapters,
            current: asset,
            offset: offset,
            playMode: playMode
        )
    }

    /// 读取书籍根目录下的可播放章节；未缓存时在后台扫描并写入缓存。
    static func loadedChapters(in root: URL) async -> [URL] {
        if let cached = BookControlChapterCache.cachedChapters(in: root) {
            return cached
        }

        let chapters = await Task.detached(priority: .userInitiated) {
            BookControlChapterLoader.playableChapters(in: root)
        }.value
        BookControlChapterCache.store(chapters, in: root)

        return chapters
    }

    // MARK: - Chapter list

    /// 载入当前书籍的章节列表（章节按钮弹层打开时调用）。
    ///
    /// 没有当前章节时不报错：清空列表进入空态，由弹层展示空提示。
    func loadChapters() async {
        guard shouldActivateControl else { return }
        guard let playback, let asset = playback.currentURL else {
            chapters = []
            chapterListRoot = nil
            currentChapterURL = nil
            isChapterListLoading = false
            return
        }

        let root = BookControlBookRootResolver.bookRoot(containing: asset, bookDisk: library?.bookDisk)
        let generation = controlGeneration
        chapterListRoot = root
        currentChapterURL = asset
        chapters = []
        isChapterListLoading = true

        let chapters = await Self.loadedChapters(in: root)

        // 场景切换会让列表请求过期：放弃结果，避免把旧书的章节带进新场景。
        guard controlGeneration == generation, shouldActivateControl else {
            isChapterListLoading = false
            return
        }

        self.chapters = chapters
        currentChapterURL = playback.currentURL
        isChapterListLoading = false
    }

    /// 直接播放用户从章节列表中选择的章节。
    func playChapter(_ chapter: URL) {
        guard shouldActivateControl, let playback else { return }
        guard !BookControlFileLocationIdentity.representsSameFile(chapter, playback.currentURL) else {
            return
        }

        // 先行高亮所选章节，避免播放器切换事件到达前列表仍停在旧章节上。
        currentChapterURL = chapter
        Task {
            await playback.play(chapter, startTime: nil)
        }
    }

    // MARK: - DB & storage events

    func handleBookDBDeleted(deletedURLs: [URL]) {
        guard let playback else { return }

        if BookControlPlaybackRequestPolicy.shouldInvalidateChapterCacheAfterDeletion(deletedURLs: deletedURLs) {
            BookControlChapterCache.removeAll()
        }

        guard BookControlPlaybackRequestPolicy.currentAssetAffectedByDeletion(
            currentAsset: playback.currentURL,
            deletedURLs: deletedURLs
        ) else { return }

        let generation = controlGeneration
        Task {
            guard BookControlPlaybackRequestPolicy.shouldApplyDeletionReset(
                currentAsset: playback.currentURL,
                deletedURLs: deletedURLs,
                currentGeneration: controlGeneration,
                requestGeneration: generation
            ) else { return }
            await playback.reset()
        }
    }

    func handleBookDBRefreshed() {
        guard BookControlPlaybackRequestPolicy.shouldInvalidateChapterCacheAfterLibraryRefresh() else {
            return
        }
        BookControlChapterCache.removeAll()
    }

    func handleStorageLocationDidReset() {
        guard let playback else { return }
        guard BookControlPlaybackRequestPolicy.shouldResetForStorageLocationChange(isSceneActive: shouldActivateControl) else {
            return
        }

        BookControlChapterCache.removeAll()

        let generation = controlGeneration
        Task {
            guard BookControlPlaybackRequestPolicy.shouldApplyStorageReset(
                currentGeneration: controlGeneration,
                requestGeneration: generation,
                isSceneActive: shouldActivateControl
            ) else { return }

            await playback.reset()
        }
    }

    private func reportUnavailable(operation: String, message: String? = nil) {
        let message = message ?? String(localized: "The playback service is unavailable.", bundle: .module)
        Self.log.error("\(Self.tag) Cannot \(operation): \(message)")
        presentError(title: String(localized: "Audiobook controls unavailable", bundle: .module), message: message)
    }

    private func presentError(title: String, message: String) {
        toast?.presentError(
            title: title,
            message: message,
            sourceWindowID: sourceWindowID
        )
    }
}
