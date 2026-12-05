import Foundation
import ProviderBook
import Testing
@testable import PluginBookDBView

// MARK: - 探针

@MainActor
private final class EmittingBookProbe: BookLibraryCapability {
    var bookDisk: URL?
    var databaseRoot = URL(fileURLWithPath: "/tmp/book-db")
    var booksValue: [BookDTO] = []

    private var observers: [UUID: (BookLibraryEvent) -> Void] = [:]

    func emit(_ event: BookLibraryEvent) {
        for callback in observers.values { callback(event) }
    }

    func books(reason: String) async -> [BookDTO] { booksValue }
    func syncImportedItems(_ items: [URL]) async throws {}
    func coverData(for bookURL: URL) async -> Data? { nil }
    func playbackState(for bookURL: URL) async -> BookPlaybackStateDTO? { nil }
    func currentBookURL() -> URL? { nil }
    func currentBookTime() -> TimeInterval? { nil }

    @discardableResult
    func addObserver(
        _ callback: @escaping (BookLibraryEvent) -> Void
    ) -> any BookLibraryObserverHandle {
        let id = UUID()
        observers[id] = callback
        return EmittingProbeHandle { [weak self] in
            self?.observers.removeValue(forKey: id)
        }
    }
}

@MainActor
private final class EmittingProbeHandle: BookLibraryObserverHandle {
    private let onCancel: () -> Void
    private var cancelled = false

    init(onCancel: @escaping () -> Void) {
        self.onCancel = onCancel
    }

    func cancel() {
        guard !cancelled else { return }
        cancelled = true
        onCancel()
    }
}

private func makeRoot(_ name: String) throws -> URL {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("\(name)-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    return root
}

private func writeAudioFiles(_ count: Int, in folder: URL) throws {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    for index in 0 ..< count {
        let name = String(format: "%03d.m4b", index)
        try Data("audio".utf8).write(to: folder.appendingPathComponent(name))
    }
}

// MARK: - 同步失败必须结束载入指示（#71）

@Suite(.serialized)
@MainActor
struct BookSyncFailureObservationTests {
    @Test
    func syncFailureStopsTheSyncingIndicator() async throws {
        let probe = EmittingBookProbe()
        let viewModel = BookGridViewModel()
        viewModel.bind(library: probe)
        let observer = DBObserver(viewModel: viewModel, library: probe)
        defer { observer.cancel() }

        probe.emit(.librarySyncing)
        #expect(viewModel.isSyncing)

        probe.emit(.librarySyncFailed)
        #expect(!viewModel.isSyncing, "同步失败同样必须结束载入指示")
    }

    @Test
    func syncSuccessStopsTheSyncingIndicator() async throws {
        let probe = EmittingBookProbe()
        let viewModel = BookGridViewModel()
        viewModel.bind(library: probe)
        let observer = DBObserver(viewModel: viewModel, library: probe)
        defer { observer.cancel() }

        probe.emit(.librarySyncing)
        probe.emit(.librarySynced)
        #expect(!viewModel.isSyncing)
    }
}

// MARK: - 章节缓存不得复活已删除的章节（#85）

@Suite(.serialized)
@MainActor
struct BookPlayableChildrenCacheTests {
    @Test
    func syncFailureDropsTheChapterCache() async throws {
        let root = try makeRoot("BookGridCacheFailure")
        defer { try? FileManager.default.removeItem(at: root) }
        let book = root.appendingPathComponent("Novel", isDirectory: true)
        try writeAudioFiles(2, in: book)

        #expect(await BookGridPlayableChildrenLoader.load(for: book).count == 2)

        try FileManager.default.removeItem(at: book.appendingPathComponent("001.m4b"))

        let probe = EmittingBookProbe()
        let viewModel = BookGridViewModel()
        viewModel.bind(library: probe)
        let observer = DBObserver(viewModel: viewModel, library: probe)
        defer { observer.cancel() }

        probe.emit(.librarySyncFailed)

        #expect(await BookGridPlayableChildrenLoader.load(for: book).count == 1)
    }

    @Test
    func fullSyncSuccessDropsTheChapterCache() async throws {
        let root = try makeRoot("BookGridCacheSuccess")
        defer { try? FileManager.default.removeItem(at: root) }
        let book = root.appendingPathComponent("Novel", isDirectory: true)
        try writeAudioFiles(2, in: book)

        #expect(await BookGridPlayableChildrenLoader.load(for: book).count == 2)
        try FileManager.default.removeItem(at: book.appendingPathComponent("001.m4b"))

        let probe = EmittingBookProbe()
        let viewModel = BookGridViewModel()
        viewModel.bind(library: probe)
        let observer = DBObserver(viewModel: viewModel, library: probe)
        defer { observer.cancel() }

        probe.emit(.librarySynced)

        #expect(await BookGridPlayableChildrenLoader.load(for: book).count == 1)
    }

    /// 在失效之前启动的扫描不允许把结果写回缓存。
    @Test
    func scanStartedBeforeInvalidationCannotWriteBackToTheCache() async throws {
        let root = try makeRoot("BookGridCacheInFlight")
        defer { try? FileManager.default.removeItem(at: root) }
        let book = root.appendingPathComponent("Novel", isDirectory: true)
        // 章节足够多，扫描才会真正跨过一个调度点。
        try writeAudioFiles(400, in: book)

        let staleScan = Task { await BookGridPlayableChildrenLoader.load(for: book) }
        BookGridPlayableChildrenLoader.invalidateCache()
        for index in 0 ..< 400 {
            try FileManager.default.removeItem(at: book.appendingPathComponent(String(format: "%03d.m4b", index)))
        }
        _ = await staleScan.value

        #expect(await BookGridPlayableChildrenLoader.load(for: book).isEmpty)
    }
}

// MARK: - 导入命名（#99 / #108）

@Suite(.serialized)
struct BookImportNamingTests {
    @Test
    func importedFolderKeepsEverythingAfterTheLastDot() async throws {
        let root = try makeRoot("BookImportFolderName")
        defer { try? FileManager.default.removeItem(at: root) }
        let source = root.appendingPathComponent("Source", isDirectory: true)
        let folder = source.appendingPathComponent("Dune.Chapterhouse", isDirectory: true)
        try writeAudioFiles(1, in: folder)
        let bookDisk = root.appendingPathComponent("audios_book", isDirectory: true)

        let copied = try await BookDBView.copyImportedItems([folder], to: bookDisk)

        #expect(copied.map(\.lastPathComponent) == ["Dune.Chapterhouse"])
        #expect(
            FileManager.default.fileExists(
                atPath: bookDisk.appendingPathComponent("Dune.Chapterhouse/000.m4b").path
            )
        )
    }

    @Test
    func importedAudioFileStillDropsItsExtension() async throws {
        let root = try makeRoot("BookImportFileName")
        defer { try? FileManager.default.removeItem(at: root) }
        let source = root.appendingPathComponent("Source", isDirectory: true)
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
        let file = source.appendingPathComponent("Chapter 01.m4b")
        try Data("audio".utf8).write(to: file)
        let bookDisk = root.appendingPathComponent("audios_book", isDirectory: true)

        let copied = try await BookDBView.copyImportedItems([file], to: bookDisk)

        #expect(copied.map(\.lastPathComponent) == ["Chapter 01"])
    }

    /// 兜底名称必须来自本地化目录，而不是写死的英文。
    ///
    /// 资源包不在测试目标里（`Bundle.module` 在测试目标中指向测试自己的包），
    /// 所以显式定位插件的资源包再查中文目录。
    @Test
    func importedAudiobookFallbackNameIsLocalized() throws {
        let bundle = try #require(Self.pluginResourceBundle())
        let chineseDirectory = try #require(bundle.url(forResource: "zh-Hans", withExtension: "lproj"))
        let chineseBundle = try #require(Bundle(url: chineseDirectory))
        let chinese = chineseBundle.localizedString(forKey: "Imported Audiobook", value: nil, table: nil)

        #expect(chinese != "Imported Audiobook", "本地化目录里必须存在中文译文")
        #expect(
            BookDBView.importedAudiobookCollectionName
                == String(localized: "Imported Audiobook", bundle: bundle)
        )
    }

    private static func pluginResourceBundle() -> Bundle? {
        let bases = Bundle.allBundles.map { $0.bundleURL.deletingLastPathComponent() }
            + [Bundle.main.bundleURL.deletingLastPathComponent()]
        for base in bases {
            let url = base.appendingPathComponent("PluginBookDBView_PluginBookDBView.bundle")
            if let bundle = Bundle(url: url) { return bundle }
        }
        return nil
    }

    @Test
    func filesWithoutASingleParentFolderUseTheLocalizedFallbackName() async throws {
        let root = try makeRoot("BookImportFallbackName")
        defer { try? FileManager.default.removeItem(at: root) }
        let firstFolder = root.appendingPathComponent("A", isDirectory: true)
        let secondFolder = root.appendingPathComponent("B", isDirectory: true)
        try FileManager.default.createDirectory(at: firstFolder, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: secondFolder, withIntermediateDirectories: true)
        let first = firstFolder.appendingPathComponent("one.m4b")
        let second = secondFolder.appendingPathComponent("two.m4b")
        try Data("audio".utf8).write(to: first)
        try Data("audio".utf8).write(to: second)
        let bookDisk = root.appendingPathComponent("audios_book", isDirectory: true)

        let copied = try await BookDBView.copyImportedItems([first, second], to: bookDisk)

        #expect(copied.map(\.lastPathComponent) == [BookDBView.importedAudiobookCollectionName])
    }
}
