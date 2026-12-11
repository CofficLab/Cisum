import Foundation
import MagicKit
import ProviderBook
import Testing
@testable import PluginBookDBView

/// 「继续收听」摘要构建策略与 ViewModel 重载逻辑。
@MainActor
private final class ContinueBookProbe: BookLibraryCapability {
    var bookDisk: URL?
    var databaseRoot = URL(fileURLWithPath: "/tmp/book-db")
    var booksValue: [BookDTO] = []
    var playbackStateValue: BookPlaybackStateDTO?
    var currentBookURLValue: URL?
    var currentBookTimeValue: TimeInterval?
    private var observers: [UUID: (BookLibraryEvent) -> Void] = [:]

    func books(reason: String) async -> [BookDTO] { booksValue }
    func syncImportedItems(_ items: [URL]) async throws {}
    func coverData(for bookURL: URL) async -> Data? { nil }
    func playbackState(for bookURL: URL) async -> BookPlaybackStateDTO? { playbackStateValue }
    func currentBookURL() -> URL? { currentBookURLValue }
    func currentBookTime() -> TimeInterval? { currentBookTimeValue }

    @discardableResult
    func addObserver(
        _ callback: @escaping (BookLibraryEvent) -> Void
    ) -> any BookLibraryObserverHandle {
        let id = UUID()
        observers[id] = callback
        return ContinueProbeHandle { [weak self] in
            self?.observers.removeValue(forKey: id)
        }
    }
}

@MainActor
private final class ContinueProbeHandle: BookLibraryObserverHandle {
    private let onCancel: () -> Void

    init(onCancel: @escaping () -> Void) {
        self.onCancel = onCancel
    }

    func cancel() {
        onCancel()
    }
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
        // 无状态时按第一章展示，占比为第 1 / 共 3 集。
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

        let probe = ContinueBookProbe()
        probe.booksValue = [BookDTO(url: folder, bookTitle: "三体-广播剧", childCount: 3, isCollection: true, order: 0)]
        let preference = folder.appendingPathComponent("152_三体1_惊鲲初现.mp3")
        probe.currentBookURLValue = preference
        probe.playbackStateValue = BookPlaybackStateDTO(currentURL: preference, time: 65)

        let viewModel = BookGridViewModel()
        viewModel.bind(library: probe)

        viewModel.handleOnAppear()

        await DeterministicWait.expect(
            "continueSummary 应在书籍载入后生成",
            timeout: 2.5
        ) { viewModel.continueSummary != nil }

        let summary = try #require(viewModel.continueSummary)
        #expect(summary.bookURL == folder)
        #expect(summary.fraction == 2.0 / 3.0)
        #expect(summary.chapterLabel.hasSuffix("三体1 惊鲲初现"))
    }

    @Test
    func viewModelClearsSummaryWithoutPreference() async throws {
        let folder = try makeTempLibrary()
        defer { try? FileManager.default.removeItem(at: folder.deletingLastPathComponent()) }

        let probe = ContinueBookProbe()
        probe.booksValue = [BookDTO(url: folder, bookTitle: "三体-广播剧", childCount: 3, isCollection: true, order: 0)]

        let viewModel = BookGridViewModel()
        viewModel.bind(library: probe)

        viewModel.handleOnAppear()

        await DeterministicWait.expect(
            "无偏好时 continueSummary 应保持为空",
            timeout: 2.5
        ) { !viewModel.isLoading }

        #expect(viewModel.continueSummary == nil)

        // 偏好出现后摘要应生成。
        let preference = folder.appendingPathComponent("000-开场.mp3")
        probe.currentBookURLValue = preference
        probe.playbackStateValue = BookPlaybackStateDTO(currentURL: preference, time: 0)
        viewModel.reloadContinueSummary()

        await DeterministicWait.expect(
            "reloadContinueSummary 后摘要应生成",
            timeout: 2.5
        ) { viewModel.continueSummary != nil }
    }

    @Test
    func viewModelDropsSummaryForMissingBook() async throws {
        let probe = ContinueBookProbe()
        probe.booksValue = [makeBook()]
        probe.currentBookURLValue = URL(fileURLWithPath: "/tmp/cisum-gone-\(UUID().uuidString)/ep.mp3")

        let viewModel = BookGridViewModel()
        viewModel.bind(library: probe)

        viewModel.handleOnAppear()

        await DeterministicWait.expect(
            "偏好书籍不在库内时摘要应为空",
            timeout: 2.5
        ) { !viewModel.isLoading }

        #expect(viewModel.continueSummary == nil)
    }
}
