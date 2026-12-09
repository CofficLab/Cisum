import Foundation
import ProviderBook
import SwiftUI

/// 有声书封面区的状态容器。
///
/// 播放与书库变化由 `BookHeroObserver` 写入；封面从书库读取，读取结果按
/// 请求代际丢弃过期响应，避免快速切章时封面错位。
@MainActor
final class BookHeroViewModel: ObservableObject {
    @Published private(set) var subject: BookHeroSubject?
    @Published private(set) var cover: Image?

    private weak var playback: (any BookHeroPlaybackCapability)?
    private weak var library: (any BookHeroLibraryCapability)?

    private var currentURL: URL?
    private var books: [BookDTO] = []
    private var booksLoaded = false
    private var generation = 0
    /// 当前封面属于哪本书；同书切章时封面不变，无需重新解码。
    private var coverBookURL: URL?

    init(
        playback: (any BookHeroPlaybackCapability)?,
        library: (any BookHeroLibraryCapability)?
    ) {
        self.playback = playback
        self.library = library
        self.currentURL = playback?.currentURL
        refreshBooks()
    }

    /// 是否展示当前章节（书名 + 章节）。
    var isHeroVisible: Bool { subject != nil }

    /// 是否展示「选一本有声书开始收听」占位：有声书场景里没有正在播放的书籍章节。
    ///
    /// 书库为空时这一屏由空仓库引导接管（`ControlView` 中引导优先于封面区），
    /// 这里仍保持 `true`，让控制区照常留出展开高度；书库非空时才真正呈现。
    var showsIdlePlaceholder: Bool { subject == nil }

    func applyAssetChanged(_ url: URL?) {
        guard url != currentURL else { return }
        currentURL = url
        resolveCurrent()
    }

    func applyLibraryChanged() {
        refreshBooks()
    }

    private func refreshBooks() {
        Task { [weak self] in
            guard let self, let library = self.library else { return }
            let loaded = await library.books()
            self.books = loaded
            self.booksLoaded = true
            self.resolveCurrent()
        }
    }

    private func resolveCurrent() {
        generation += 1
        let generation = generation

        guard let url = currentURL, isBookAsset(url) else {
            subject = nil
            cover = nil
            coverBookURL = nil
            return
        }

        // 书库列表还没加载完时先用章节名兜底，加载完再换成书名。
        let resolved = booksLoaded
            ? BookHeroSubjectResolver.resolve(chapterURL: url, books: books)
            : BookHeroSubject(
                bookTitle: url.deletingPathExtension().lastPathComponent,
                chapterTitle: nil,
                bookURL: nil
            )
        subject = resolved

        guard let bookURL = resolved.bookURL else {
            cover = nil
            coverBookURL = nil
            return
        }

        // 同一本书内切章：封面不变。保留已有封面并跳过重新解码，
        // 否则每次切章都会闪一下并白跑一次解码。
        guard bookURL != coverBookURL else { return }

        Task { [weak self] in
            guard let self, let library = self.library else { return }
            let data = await library.coverData(for: bookURL)
            // 解码在后台线程按封面区尺寸降采样完成，主 actor 只接收结果。
            guard let image = await CoverImageDecoder.image(
                from: data,
                maxPixelSize: Self.coverMaxPixelSize
            ), generation == self.generation else { return }
            self.cover = image
            self.coverBookURL = bookURL
        }
    }

    /// 封面区展示尺寸有限，按长边上限降采样即可。
    private nonisolated static let coverMaxPixelSize = 1024

    /// 当前播放文件是否属于有声书库。
    ///
    /// 切场景只停止播放、不重置引擎，音乐曲目会继续留在 `currentURL`；
    /// 不按书库边界过滤会把音乐文件名当成书名显示。
    private func isBookAsset(_ url: URL) -> Bool {
        guard let disk = library?.bookDisk else { return false }
        let diskPath = Self.stablePath(for: disk)
        let assetPath = Self.stablePath(for: url)
        let prefix = diskPath.hasSuffix("/") ? diskPath : diskPath + "/"
        return assetPath == diskPath || assetPath.hasPrefix(prefix)
    }

    private static func stablePath(for url: URL) -> String {
        if FileManager.default.fileExists(atPath: url.path) {
            return url.resolvingSymlinksInPath().standardizedFileURL.path
        }
        return url.standardizedFileURL.path
    }
}
