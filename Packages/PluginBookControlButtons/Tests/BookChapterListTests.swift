import Foundation
import MagicKit
import MagicPlayMan
import ProviderPlayback
import Testing

@testable import PluginBookControlButtons

// MARK: - Probes

@MainActor
private final class ChapterListPlaybackProbe: BookControlPlaybackCapability {
    var isPlaying = false
    var isLoading = false
    var playMode: PlaybackMode = .sequence
    var currentURL: URL?
    var playedURLs: [(url: URL, startTime: TimeInterval?)] = []

    func toggle() {}
    func setPlayMode(_ mode: PlaybackMode) { playMode = mode }
    func reset() async {}

    func play(_ url: URL, startTime: TimeInterval?) async {
        playedURLs.append((url, startTime))
        currentURL = url
    }

    @discardableResult
    func addObserver(
        _ callback: @escaping (BookControlPlaybackEvent) -> Void
    ) -> any BookControlPlaybackObserverHandle {
        ChapterListNoopHandle()
    }
}

@MainActor
private final class ChapterListLibraryProbe: BookControlLibraryCapability {
    var bookDisk: URL?

    @discardableResult
    func addObserver(
        _ callback: @escaping (BookControlLibraryEvent) -> Void
    ) -> any BookControlLibraryObserverHandle {
        ChapterListNoopHandle()
    }
}

@MainActor
private final class ChapterListToastProbe: BookControlToastCapability {
    var errors: [(title: String, message: String, sourceWindowID: String?)] = []

    func presentError(title: String, message: String, sourceWindowID: String?) {
        errors.append((title, message, sourceWindowID))
    }
}

@MainActor
private final class ChapterListNoopHandle: BookControlPlaybackObserverHandle,
    BookControlSceneObserverHandle, BookControlLibraryObserverHandle {
    func cancel() {}
}

// MARK: - Fixture

private struct ChapterListBookFixture {
    let root: URL
    let disk: URL
    let book: URL
    let chapters: [URL]

    @MainActor
    static func make(chapterNames: [String]) throws -> ChapterListBookFixture {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let disk = root.appendingPathComponent("books", isDirectory: true)
        let book = disk.appendingPathComponent("Novel", isDirectory: true)
        try FileManager.default.createDirectory(at: book, withIntermediateDirectories: true)

        let chapters = chapterNames.map { book.appendingPathComponent($0) }
        for chapter in chapters {
            try Data("audio".utf8).write(to: chapter)
        }
        try Data("notes".utf8).write(to: book.appendingPathComponent("notes.txt"))

        return ChapterListBookFixture(root: root, disk: disk, book: book, chapters: chapters)
    }

    @MainActor
    func cleanUp() {
        BookControlChapterCache.removeAll()
        try? FileManager.default.removeItem(at: root)
    }
}

// MARK: - Tests

@MainActor
struct BookChapterListTests {
    @Test
    func loadChaptersListsPlayableChaptersInOrder() async throws {
        let fixture = try ChapterListBookFixture.make(chapterNames: ["02.m4b", "01.m4b", "03.m4b"])
        defer { fixture.cleanUp() }

        let playback = ChapterListPlaybackProbe()
        playback.currentURL = fixture.chapters[0]
        let library = ChapterListLibraryProbe()
        library.bookDisk = fixture.disk
        let viewModel = BookControlViewModel(
            targetScene: .audiobooks,
            playback: playback,
            library: library
        )
        viewModel.handleSceneChange(.audiobooks)

        await viewModel.loadChapters()

        #expect(viewModel.chapters.map(\.lastPathComponent) == ["01.m4b", "02.m4b", "03.m4b"])
        #expect(viewModel.chapterListRoot?.standardizedFileURL == fixture.book.standardizedFileURL)
        #expect(viewModel.currentChapterURL == fixture.chapters[0])
        #expect(!viewModel.isChapterListLoading)
    }

    @Test
    func loadChaptersWithoutCurrentChapterShowsEmptyState() async {
        let playback = ChapterListPlaybackProbe()
        let toast = ChapterListToastProbe()
        let viewModel = BookControlViewModel(
            targetScene: .audiobooks,
            playback: playback,
            toast: toast
        )
        viewModel.handleSceneChange(.audiobooks)

        await viewModel.loadChapters()

        // 没有当前章节时不弹错误提示，进入空态由弹层展示空提示。
        #expect(toast.errors.isEmpty)
        #expect(viewModel.chapters.isEmpty)
        #expect(!viewModel.isChapterListLoading)
        #expect(viewModel.chapterListRoot == nil)
        #expect(viewModel.currentChapterURL == nil)
    }

    @Test
    func loadChaptersWithoutCurrentChapterClearsPreviousList() async throws {
        let fixture = try ChapterListBookFixture.make(chapterNames: ["01.m4b", "02.m4b"])
        defer { fixture.cleanUp() }

        let playback = ChapterListPlaybackProbe()
        playback.currentURL = fixture.chapters[0]
        let library = ChapterListLibraryProbe()
        library.bookDisk = fixture.disk
        let viewModel = BookControlViewModel(
            targetScene: .audiobooks,
            playback: playback,
            library: library
        )
        viewModel.handleSceneChange(.audiobooks)
        await viewModel.loadChapters()
        #expect(!viewModel.chapters.isEmpty)

        // 播放被重置后再打开列表：不残留上一本书的章节。
        playback.currentURL = nil
        await viewModel.loadChapters()

        #expect(viewModel.chapters.isEmpty)
        #expect(viewModel.chapterListRoot == nil)
        #expect(viewModel.currentChapterURL == nil)
    }

    @Test
    func loadChaptersDoesNothingOutsideAudiobooksScene() async throws {
        let fixture = try ChapterListBookFixture.make(chapterNames: ["01.m4b"])
        defer { fixture.cleanUp() }

        let playback = ChapterListPlaybackProbe()
        playback.currentURL = fixture.chapters[0]
        let viewModel = BookControlViewModel(
            targetScene: .audiobooks,
            playback: playback
        )

        await viewModel.loadChapters()

        #expect(viewModel.chapters.isEmpty)
        #expect(viewModel.chapterListRoot == nil)
    }

    @Test
    func playChapterPlaysSelectionOnceAndHighlightsIt() async throws {
        let fixture = try ChapterListBookFixture.make(chapterNames: ["01.m4b", "02.m4b", "03.m4b"])
        defer { fixture.cleanUp() }

        let playback = ChapterListPlaybackProbe()
        playback.currentURL = fixture.chapters[0]
        let library = ChapterListLibraryProbe()
        library.bookDisk = fixture.disk
        let viewModel = BookControlViewModel(
            targetScene: .audiobooks,
            playback: playback,
            library: library
        )
        viewModel.handleSceneChange(.audiobooks)
        await viewModel.loadChapters()

        let target = fixture.chapters[2]
        viewModel.playChapter(target)

        await DeterministicWait.expect(
            "playback 应收到选中的章节",
            timeout: 2.0
        ) { playback.playedURLs.count == 1 }
        #expect(playback.playedURLs.first?.url == target)
        #expect(playback.playedURLs.first?.startTime == nil)
        #expect(viewModel.currentChapterURL == target)

        // 点选正在播放的章节不重复触发播放。
        viewModel.playChapter(target)
        try await Task.sleep(for: .milliseconds(50))
        #expect(playback.playedURLs.count == 1)
    }

    @Test
    func assetChangedUpdatesCurrentChapter() {
        let viewModel = BookControlViewModel(
            targetScene: .audiobooks,
            playback: ChapterListPlaybackProbe()
        )
        let chapter = URL(fileURLWithPath: "/tmp/books/Novel/02.m4b")

        viewModel.applyAssetChanged(chapter)

        #expect(viewModel.currentChapterURL == chapter)
    }
}
