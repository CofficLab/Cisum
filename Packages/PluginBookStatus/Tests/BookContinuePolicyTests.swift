import Foundation
import KernelCore
import MagicKit
import ProviderBook
import ProviderControlView
import ProviderPlayback
import ProviderPlugin
import ProviderScene
import Testing
@testable import PluginBookStatus

@MainActor
private final class ContinueProbeHandle: BookStatusLibraryObserverHandle {
    private let onCancel: () -> Void

    init(onCancel: @escaping () -> Void) {
        self.onCancel = onCancel
    }

    func cancel() {
        onCancel()
    }
}

@MainActor
private func waitUntil(
    timeout: TimeInterval = 2.5,
    _ condition: @MainActor () -> Bool
) async -> Bool {
    let deadline = Date().addingTimeInterval(timeout)
    while Date() < deadline {
        if condition() { return true }
        try? await Task.sleep(for: .milliseconds(20))
    }
    return condition()
}

@MainActor
struct BookContinuePolicyTests {

    private let bookFolder = URL(fileURLWithPath: "/tmp/Lib/BookA")
    private let children = [
        URL(fileURLWithPath: "/tmp/Lib/BookA/000-开场.mp3"),
        URL(fileURLWithPath: "/tmp/Lib/BookA/152_三体1_惊鲲初现.mp3"),
        URL(fileURLWithPath: "/tmp/Lib/BookA/153_尾声.mp3"),
    ]

    private func makeBook() -> BookDTO {
        BookDTO(url: bookFolder, bookTitle: "三体-广播剧", childCount: 3, isCollection: true, order: 0)
    }

    // MARK: - makeSummary

    @Test
    func buildsSummaryWithStateAndIndex() throws {
        let state = BookPlaybackStateDTO(
            currentURL: bookFolder.appendingPathComponent("152_三体1_惊鲲初现.mp3"),
            time: 65
        )

        let summary = BookContinuePolicy.makeSummary(
            book: makeBook(),
            state: state,
            preferredTime: nil,
            children: children
        )

        let unwrapped = try #require(summary)
        #expect(unwrapped.bookURL == bookFolder)
        #expect(unwrapped.bookTitle == "三体-广播剧")
        #expect(unwrapped.fraction == 2.0 / 3.0)
        #expect(unwrapped.time == 65)
        #expect(unwrapped.chapterLabel.hasSuffix("三体1 惊鲲初现"))
        #expect(unwrapped.chapterLabel.contains("·"))
    }

    @Test
    func fallsBackToPreferredTimeWithoutState() throws {
        let summary = BookContinuePolicy.makeSummary(
            book: makeBook(),
            state: nil,
            preferredTime: 12,
            children: children
        )

        let unwrapped = try #require(summary)
        #expect(unwrapped.time == 12)
        #expect(unwrapped.fraction == 1.0 / 3.0)
        #expect(unwrapped.chapterLabel.hasSuffix("开场"))
    }

    @Test
    func summaryNilWhenChildrenMissing() throws {
        let summary = BookContinuePolicy.makeSummary(
            book: makeBook(),
            state: nil,
            preferredTime: nil,
            children: []
        )
        #expect(summary == nil)
    }

    @Test
    func chapterLabelWithoutIndexWhenSingleChild() throws {
        let single = [URL(fileURLWithPath: "/tmp/Lib/BookA/全书.mp3")]
        let state = BookPlaybackStateDTO(
            currentURL: URL(fileURLWithPath: "/tmp/Lib/BookA/全书.mp3"),
            time: nil
        )

        let summary = BookContinuePolicy.makeSummary(
            book: BookDTO(url: bookFolder, bookTitle: "单本", childCount: 1, isCollection: false, order: 0),
            state: state,
            preferredTime: nil,
            children: single
        )

        let unwrapped = try #require(summary)
        #expect(unwrapped.fraction == nil)
        #expect(unwrapped.chapterLabel == "全书")
    }

    // MARK: - matchedBook

    @Test
    func matchedBookPrefersExactMatch() {
        let book = makeBook()
        let other = BookDTO(url: URL(fileURLWithPath: "/tmp/Lib/Other"), bookTitle: "Other", childCount: 0, isCollection: false, order: 1)

        #expect(BookContinuePolicy.matchedBook(for: book.url, in: [other, book])?.url == book.url)
        #expect(BookContinuePolicy.matchedBook(for: URL(fileURLWithPath: "/tmp/None"), in: [book]) == nil)
    }

    // MARK: - Visibility

    @Test
    func visibilityRequiresAudiobooksSceneAndNonPlayingState() {
        let summary = BookContinueSummary(
            bookURL: bookFolder,
            bookTitle: "三体-广播剧",
            chapterLabel: "Episode 2 of 3",
            fraction: 2.0 / 3.0,
            time: 65
        )

        #expect(BookContinueVisibilityPolicy.shouldShow(summary: summary, scene: .audiobooks, state: .idle))
        #expect(BookContinueVisibilityPolicy.shouldShow(summary: summary, scene: .audiobooks, state: .paused))
        #expect(!BookContinueVisibilityPolicy.shouldShow(summary: summary, scene: .audiobooks, state: .playing))
        #expect(!BookContinueVisibilityPolicy.shouldShow(summary: summary, scene: .audiobooks, state: .loading(.downloading(0.2))))
        #expect(!BookContinueVisibilityPolicy.shouldShow(summary: summary, scene: .audiobooks, state: .willPlay))
        #expect(!BookContinueVisibilityPolicy.shouldShow(summary: summary, scene: .music, state: .idle))
        #expect(!BookContinueVisibilityPolicy.shouldShow(summary: nil, scene: .audiobooks, state: .idle))
    }

    // MARK: - ViewModel

    /// 在临时目录里搭一个真实存在的三章节书：`matchedBook` 与章节扫描
    /// 都依赖磁盘现状，纯内存路径过不了存在性检查。
    private func makeTempLibrary() throws -> URL {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("cisum-continue-\(UUID().uuidString)", isDirectory: true)
        let folder = root.appendingPathComponent("BookA", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for name in ["000-开场.mp3", "152_三体1_惊鲲初现.mp3", "153_尾声.mp3"] {
            FileManager.default.createFile(atPath: folder.appendingPathComponent(name).path, contents: Data())
        }
        return folder
    }

    @Test
    func viewModelBuildsSummaryFromPreference() async throws {
        let folder = try makeTempLibrary()
        defer { try? FileManager.default.removeItem(at: folder.deletingLastPathComponent()) }

        let playback = PlaybackStub()
        let library = LibraryStub()
        library.booksToReturn = [BookDTO(url: folder, bookTitle: "三体-广播剧", childCount: 3, isCollection: true, order: 0)]
        let preference = folder.appendingPathComponent("152_三体1_惊鲲初现.mp3")
        library.currentBookURLValue = preference
        library.playbackStateValue = BookPlaybackStateDTO(currentURL: preference, time: 65)

        let capability = BookLoadingPlaybackCapabilityAdapter(playback: playback)
        let viewModel = BookContinueViewModel(
            playback: capability,
            scene: .audiobooks,
            library: library
        )
        defer { viewModel.stop() }

        #expect(await waitUntil { viewModel.summary != nil })

        let summary = try #require(viewModel.summary)
        #expect(summary.bookURL == folder)
        #expect(summary.fraction == 2.0 / 3.0)
        #expect(summary.chapterLabel.hasSuffix("三体1 惊鲲初现"))
        #expect(viewModel.isVisible)
    }

    @Test
    func viewModelClearsSummaryWithoutPreference() async throws {
        let folder = try makeTempLibrary()
        defer { try? FileManager.default.removeItem(at: folder.deletingLastPathComponent()) }

        let playback = PlaybackStub()
        let library = LibraryStub()
        library.booksToReturn = [BookDTO(url: folder, bookTitle: "三体-广播剧", childCount: 3, isCollection: true, order: 0)]

        let capability = BookLoadingPlaybackCapabilityAdapter(playback: playback)
        let viewModel = BookContinueViewModel(
            playback: capability,
            scene: .audiobooks,
            library: library
        )
        defer { viewModel.stop() }

        try? await Task.sleep(for: .milliseconds(120))
        #expect(viewModel.summary == nil)
        #expect(!viewModel.isVisible)

        let preference = folder.appendingPathComponent("000-开场.mp3")
        library.currentBookURLValue = preference
        library.playbackStateValue = BookPlaybackStateDTO(currentURL: preference, time: 0)
        viewModel.reloadSummary()

        #expect(await waitUntil { viewModel.summary != nil })
        #expect(viewModel.isVisible)
    }

    @Test
    func viewModelDropsSummaryForMissingBook() async throws {
        let playback = PlaybackStub()
        let library = LibraryStub()
        library.booksToReturn = [makeBook()]
        library.currentBookURLValue = URL(fileURLWithPath: "/tmp/cisum-gone-\(UUID().uuidString)/ep.mp3")

        let capability = BookLoadingPlaybackCapabilityAdapter(playback: playback)
        let viewModel = BookContinueViewModel(
            playback: capability,
            scene: .audiobooks,
            library: library
        )
        defer { viewModel.stop() }

        try? await Task.sleep(for: .milliseconds(120))
        #expect(viewModel.summary == nil)
        #expect(!viewModel.isVisible)
    }

    @Test
    func visibilityFollowsSceneAndPlaybackState() async throws {
        let folder = try makeTempLibrary()
        defer { try? FileManager.default.removeItem(at: folder.deletingLastPathComponent()) }

        let playback = PlaybackStub()
        let library = LibraryStub()
        library.booksToReturn = [BookDTO(url: folder, bookTitle: "三体-广播剧", childCount: 3, isCollection: true, order: 0)]
        library.currentBookURLValue = folder.appendingPathComponent("000-开场.mp3")

        let capability = BookLoadingPlaybackCapabilityAdapter(playback: playback)
        let viewModel = BookContinueViewModel(
            playback: capability,
            scene: .audiobooks,
            library: library
        )
        defer { viewModel.stop() }

        #expect(await waitUntil { viewModel.summary != nil })
        #expect(viewModel.isVisible)

        viewModel.handlePlaybackStateChanged(.playing)
        #expect(!viewModel.isVisible)

        viewModel.handlePlaybackStateChanged(.paused)
        #expect(viewModel.isVisible)

        viewModel.handlePlaybackStateChanged(.loading(.connecting))
        #expect(!viewModel.isVisible)

        viewModel.handlePlaybackStateChanged(.failed(.networkError("offline")))
        #expect(viewModel.isVisible)

        viewModel.handleSceneChanged(.music)
        #expect(!viewModel.isVisible)

        viewModel.handleSceneChanged(.audiobooks)
        #expect(viewModel.isVisible)
    }

    @Test
    func continueTapResumesSavedChapterAtSavedTime() async throws {
        let folder = try makeTempLibrary()
        defer { try? FileManager.default.removeItem(at: folder.deletingLastPathComponent()) }

        let playback = PlaybackStub()
        let library = LibraryStub()
        library.booksToReturn = [BookDTO(url: folder, bookTitle: "三体-广播剧", childCount: 3, isCollection: true, order: 0)]
        let preference = folder.appendingPathComponent("152_三体1_惊鲲初现.mp3")
        library.currentBookURLValue = preference
        library.playbackStateValue = BookPlaybackStateDTO(currentURL: preference, time: 65)

        let capability = BookLoadingPlaybackCapabilityAdapter(playback: playback)
        let viewModel = BookContinueViewModel(
            playback: capability,
            scene: .audiobooks,
            library: library
        )
        defer { viewModel.stop() }

        #expect(await waitUntil { viewModel.summary != nil })
        viewModel.handleContinueTap()

        #expect(await waitUntil { playback.playCalls.count == 1 })
        let call = try #require(playback.playCalls.first)
        #expect(BookPlaybackOrdering.representsSameFile(call.url, preference))
        #expect(call.startTime == 65)
    }

    @Test
    func continueTapFallsBackToFirstChapterWithoutState() async throws {
        let folder = try makeTempLibrary()
        defer { try? FileManager.default.removeItem(at: folder.deletingLastPathComponent()) }

        let playback = PlaybackStub()
        let library = LibraryStub()
        library.booksToReturn = [BookDTO(url: folder, bookTitle: "三体-广播剧", childCount: 3, isCollection: true, order: 0)]
        library.currentBookURLValue = folder.appendingPathComponent("000-开场.mp3")

        let capability = BookLoadingPlaybackCapabilityAdapter(playback: playback)
        let viewModel = BookContinueViewModel(
            playback: capability,
            scene: .audiobooks,
            library: library
        )
        defer { viewModel.stop() }

        #expect(await waitUntil { viewModel.summary != nil })
        viewModel.handleContinueTap()

        #expect(await waitUntil { playback.playCalls.count == 1 })
        let call = try #require(playback.playCalls.first)
        #expect(call.url.lastPathComponent == "000-开场.mp3")
        #expect(call.startTime == nil)
    }
}
