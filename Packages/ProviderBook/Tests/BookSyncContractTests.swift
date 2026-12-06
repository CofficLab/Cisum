import Foundation
import ProviderBook
import SwiftData
import Testing
@testable import ProviderBookData

@MainActor
private final class BookSyncEventRecorder {
    private(set) var events: [String] = []

    func record(_ event: BookProvidingEvent) {
        switch event {
        case .librarySyncing: events.append("syncing")
        case .librarySynced: events.append("synced")
        case .librarySyncFailed: events.append("syncFailed")
        case .libraryChanged: events.append("changed")
        case .libraryDeleted: events.append("deleted")
        case .playbackStateChanged: events.append("playback")
        case .storageLocationChanged: events.append("storage")
        }
    }

    func reset() {
        events.removeAll()
    }
}

private func makeBookDB(
    reason: String,
    recorder: BookSyncEventRecorder? = nil
) throws -> BookDB {
    let schema = Schema([BookModel.self, BookState.self])
    let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
    let container = try ModelContainer(for: schema, configurations: [configuration])
    return BookDB(
        container,
        reason: reason,
        eventHandler: { event in recorder?.record(event) }
    )
}

/// 建一个「可读但不可写」的数据库：`ModelContext.save()` 必然抛错，
/// 用来验证同步失败时的终态事件。临时目录由调用方在测试结束时清理。
private func makeReadOnlyBookDB(
    reason: String,
    recorder: BookSyncEventRecorder?
) throws -> (db: BookDB, storeURL: URL) {
    let schema = Schema([BookModel.self, BookState.self])
    let storeURL = FileManager.default.temporaryDirectory
        .appendingPathComponent("BookReadOnly-\(UUID().uuidString).store")

    // 先建出可写的存储文件，再以只读配置打开同一个文件。
    let writable = ModelConfiguration(schema: schema, url: storeURL)
    _ = try ModelContainer(for: schema, configurations: [writable])

    // 存储文件改为只读：容器仍可打开，但任何 save() 都会失败。
    // （`allowsSave: false` 在当前系统上会让 SwiftData 把存储解析成 /dev/null 并直接失败。）
    try FileManager.default.setAttributes([.posixPermissions: 0o444], ofItemAtPath: storeURL.path)
    let container = try ModelContainer(for: schema, configurations: [writable])

    return (
        BookDB(
            container,
            reason: reason,
            eventHandler: { event in recorder?.record(event) }
        ),
        storeURL
    )
}

private func makeBookRoot(_ name: String) throws -> URL {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("\(name)-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    return root
}

private func writeAudioFile(at url: URL) throws {
    try Data("audio".utf8).write(to: url)
}

// MARK: - 同步终态契约（#71 / #98 / #73）

@MainActor
struct BookSyncTerminalEventTests {
    /// 全量同步落盘失败时不得报告成功。
    @Test
    func failedFullSyncPublishesFailureTerminalInsteadOfSuccess() async throws {
        let root = try makeBookRoot("BookSyncFailure")
        defer { try? FileManager.default.removeItem(at: root) }
        let book = root.appendingPathComponent("001.m4b")
        try writeAudioFile(at: book)

        let recorder = BookSyncEventRecorder()
        let (db, storeURL) = try makeReadOnlyBookDB(reason: "failedFullSync", recorder: recorder)
        defer { try? FileManager.default.removeItem(at: storeURL) }

        await db.sync([book], isFirst: true)

        #expect(recorder.events == ["syncing", "syncFailed"])
        #expect(!recorder.events.contains("synced"))
    }

    /// 导入同步失败时同样只发失败终态，并且把错误抛回调用方。
    @Test
    func failedImportSyncPublishesFailureTerminalAndThrows() async throws {
        let root = try makeBookRoot("BookImportFailure")
        defer { try? FileManager.default.removeItem(at: root) }
        let book = root.appendingPathComponent("001.m4b")
        try writeAudioFile(at: book)

        let recorder = BookSyncEventRecorder()
        let (db, storeURL) = try makeReadOnlyBookDB(reason: "failedImport", recorder: recorder)
        defer { try? FileManager.default.removeItem(at: storeURL) }

        await #expect(throws: (any Error).self) {
            try await db.syncImportedItems([book])
        }

        #expect(recorder.events == ["syncing", "syncFailed"])
        #expect(!recorder.events.contains("synced"))
    }

    /// 导入路径与增量路径都必须以成功终态收尾，否则载入指示永远不结束。
    @Test
    func importAndIncrementalSyncEndWithSuccessTerminal() async throws {
        let root = try makeBookRoot("BookSyncTerminal")
        defer { try? FileManager.default.removeItem(at: root) }
        let imported = root.appendingPathComponent("001.m4b")
        let incremental = root.appendingPathComponent("002.m4b")
        try writeAudioFile(at: imported)
        try writeAudioFile(at: incremental)

        let recorder = BookSyncEventRecorder()
        let db = try makeBookDB(reason: "terminalEvents", recorder: recorder)

        try await db.syncImportedItems([imported])
        #expect(recorder.events.first == "syncing")
        #expect(recorder.events.last == "synced")
        #expect(recorder.events.filter { $0 == "synced" }.count == 1)

        recorder.reset()
        await db.sync([incremental], isFirst: false)
        #expect(recorder.events.first == "syncing")
        #expect(recorder.events.last == "synced")
        #expect(recorder.events.filter { $0 == "synced" }.count == 1)
    }

    /// 关停之后，在途同步的完成事件不得再发布。
    @Test
    func shutdownDatabaseStopsPublishingEvents() async throws {
        let root = try makeBookRoot("BookShutdown")
        defer { try? FileManager.default.removeItem(at: root) }
        let book = root.appendingPathComponent("001.m4b")
        try writeAudioFile(at: book)

        let recorder = BookSyncEventRecorder()
        let db = try makeBookDB(reason: "shutdown", recorder: recorder)

        db.shutdown()
        await db.sync([book], isFirst: true)

        #expect(recorder.events.isEmpty)
    }

    /// 关停后的仓库不得再接受导入。
    @Test
    func shutdownRepositoryStopsAcceptingImportedItems() async throws {
        let root = try makeBookRoot("BookRepoShutdown")
        defer { try? FileManager.default.removeItem(at: root) }
        let disk = root.appendingPathComponent("audios_book", isDirectory: true)
        try FileManager.default.createDirectory(at: disk, withIntermediateDirectories: true)
        let book = disk.appendingPathComponent("001.m4b")
        try writeAudioFile(at: book)

        let recorder = BookSyncEventRecorder()
        let db = try makeBookDB(reason: "repoShutdown", recorder: recorder)
        let repo = try BookRepo(disk: disk, db: db)

        repo.shutdown()
        // 关停后不再抛错也不再同步：调用方拿不到任何事件。
        try await repo.syncImportedItems([book])

        #expect(recorder.events.isEmpty)
    }
}

// MARK: - 导入路径必须落在自己的磁盘上（#84）

@MainActor
struct BookRepoImportContainmentTests {
    @Test
    func repositoryRejectsItemsOutsideItsOwnDisk() async throws {
        let root = try makeBookRoot("BookImportContainment")
        defer { try? FileManager.default.removeItem(at: root) }
        let disk = root.appendingPathComponent("audios_book", isDirectory: true)
        let otherRoot = root.appendingPathComponent("Other", isDirectory: true)
        try FileManager.default.createDirectory(at: disk, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: otherRoot, withIntermediateDirectories: true)
        let foreign = otherRoot.appendingPathComponent("001.m4b")
        try writeAudioFile(at: foreign)

        let db = try makeBookDB(reason: "importContainment")
        let repo = try BookRepo(disk: disk, db: db)
        defer { repo.shutdown() }

        await #expect(throws: BookPluginError.self) {
            try await repo.syncImportedItems([foreign])
        }

        let dtos = try await db.allBookDTOs()
        #expect(!dtos.contains { $0.url == foreign })
    }
}

// MARK: - 播放状态（#42）

@MainActor
struct BookPlaybackStatePersistenceTests {
    @Test
    func switchingChapterResetsSavedTime() async throws {
        let root = try makeBookRoot("BookChapterSwitch")
        defer { try? FileManager.default.removeItem(at: root) }
        let book = root.appendingPathComponent("Novel", isDirectory: true)
        try FileManager.default.createDirectory(at: book, withIntermediateDirectories: true)
        let first = book.appendingPathComponent("001.m4b")
        let second = book.appendingPathComponent("002.m4b")
        try writeAudioFile(at: first)
        try writeAudioFile(at: second)

        let db = try makeBookDB(reason: "chapterSwitch")

        try await db.savePlaybackState(for: book, currentURL: first, time: 300)
        try await db.savePlaybackState(for: book, currentURL: second, time: nil)

        let state = try await db.playbackState(for: book)
        #expect(state?.currentURL == second)
        #expect(state?.time == 0)
    }

    @Test
    func savingSameChapterWithoutTimeKeepsProgress() async throws {
        let root = try makeBookRoot("BookSameChapter")
        defer { try? FileManager.default.removeItem(at: root) }
        let book = root.appendingPathComponent("Novel", isDirectory: true)
        try FileManager.default.createDirectory(at: book, withIntermediateDirectories: true)
        let first = book.appendingPathComponent("001.m4b")
        try writeAudioFile(at: first)

        let db = try makeBookDB(reason: "sameChapter")

        try await db.savePlaybackState(for: book, currentURL: first, time: 300)
        try await db.savePlaybackState(for: book, currentURL: first, time: nil)

        let state = try await db.playbackState(for: book)
        #expect(state?.time == 300)
    }
}

// MARK: - 删除最后一个章节（#46）

@MainActor
struct BookDeleteParentMetadataTests {
    @Test
    func deletingLastChapterClearsParentChildCount() async throws {
        let root = try makeBookRoot("BookDeleteLastChapter")
        defer { try? FileManager.default.removeItem(at: root) }
        let book = root.appendingPathComponent("Novel", isDirectory: true)
        try FileManager.default.createDirectory(at: book, withIntermediateDirectories: true)
        let chapter = book.appendingPathComponent("001.m4b")
        try writeAudioFile(at: chapter)

        let db = try makeBookDB(reason: "deleteLastChapter")
        await db.sync([book], isFirst: true)

        let before = try await db.allBookDTOs()
        #expect(before.first { $0.url == book }?.childCount == 1)

        try FileManager.default.removeItem(at: chapter)
        await db.delete(urls: [chapter])

        let after = try await db.allBookDTOs()
        let parent = try #require(after.first { $0.url == book })
        #expect(parent.childCount == 0)
        #expect(!BookRepo.isDisplayableLibraryItem(parent, libraryRoot: root))
    }
}

// MARK: - 展示标题（#108）

struct BookDisplayTitleTests {
    @Test
    func folderTitleKeepsEverythingAfterTheLastDot() throws {
        let root = try makeBookRoot("BookFolderTitle")
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = root.appendingPathComponent("Fourth Wing (The Empyrean, Book 2.5)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try writeAudioFile(at: folder.appendingPathComponent("001.m4b"))

        #expect(BookLibraryItemSupport.displayTitle(for: folder) == "Fourth Wing (The Empyrean, Book 2.5)")
        #expect(BookModel(url: folder).bookTitle == "Fourth Wing (The Empyrean, Book 2.5)")
    }

    @Test
    func fileTitleStillDropsThePathExtension() throws {
        let root = try makeBookRoot("BookFileTitle")
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("Chapter 01.m4b")
        try writeAudioFile(at: file)

        #expect(BookLibraryItemSupport.displayTitle(for: file) == "Chapter 01")
    }

    @Test
    func fullSyncKeepsFolderNamesThatContainDots() async throws {
        let root = try makeBookRoot("BookTitleRepair")
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = root.appendingPathComponent("Dune.Chapterhouse", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try writeAudioFile(at: folder.appendingPathComponent("001.m4b"))

        let db = try makeBookDB(reason: "titleRepair")
        await db.sync([folder], isFirst: true)

        let dtos = try await db.allBookDTOs()
        let dto = try #require(dtos.first { $0.url == folder })
        #expect(dto.bookTitle == "Dune.Chapterhouse")
    }
}
