import MagicKit
import CisumProviderStorage
import Combine
import Foundation
import KernelCore
import ProviderPlugin
import KitAppEvents
import ProviderBook
import ProviderBookData
import Testing
@testable import PluginBookDBData

private func canonicalBookPaths(_ urls: [URL]) -> [String] {
    urls.map { $0.resolvingSymlinksInPath().standardizedFileURL.path }
}

@MainActor
private final class BookTestStorageObserverHandle: StorageProvidingObserverHandle {
    private var onCancel: (() -> Void)?

    init(onCancel: @escaping () -> Void) {
        self.onCancel = onCancel
    }

    func cancel() {
        onCancel?()
        onCancel = nil
    }
}

@MainActor
private final class BookTestStorageProvider: @preconcurrency StorageProviding {
    let objectWillChange = ObservableObjectPublisher()

    private(set) var currentStorageLocation: StorageLocation?
    private(set) var storageRoot: URL?
    private let fallbackDatabaseRoot: URL
    private var observers: [UUID: (StorageProvidingEvent) -> Void] = [:]

    init(storageRoot: URL?, databaseRoot: URL) {
        self.storageRoot = storageRoot
        self.fallbackDatabaseRoot = databaseRoot
        currentStorageLocation = storageRoot == nil ? nil : .local
    }

    var hasUsableStorageLocation: Bool { storageRoot != nil }
    var isICloudStorageAvailable: Bool { false }
    var databaseRoot: URL { storageRoot?.appendingPathComponent("database") ?? fallbackDatabaseRoot }

    func storageRoot(for location: StorageLocation) -> URL? {
        location == .local ? storageRoot : nil
    }

    func databaseFile(name: String) throws -> URL {
        let directory = databaseRoot.appendingPathComponent(name, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory.appendingPathComponent("\(name).db")
    }

    func pluginDataDirectory(for pluginID: String) -> URL {
        let directory = databaseRoot.appendingPathComponent(pluginID, isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    func setStorageLocation(_ location: StorageLocation?) {
        currentStorageLocation = location
        if location != .local { storageRoot = nil }
        notify(.locationChanged(location))
    }

    func resetStorageLocation() {
        currentStorageLocation = nil
        storageRoot = nil
        notify(.locationChanged(nil))
    }

    func addObserver(
        _ callback: @escaping (StorageProvidingEvent) -> Void
    ) -> any StorageProvidingObserverHandle {
        let id = UUID()
        observers[id] = callback
        return BookTestStorageObserverHandle { [weak self] in
            self?.observers.removeValue(forKey: id)
        }
    }

    func updateStorageRoot(_ root: URL?) {
        storageRoot = root
        currentStorageLocation = root == nil ? nil : .local
        notify(.storageAvailabilityChanged)
    }

    var activeObserverCount: Int { observers.count }

    private func notify(_ event: StorageProvidingEvent) {
        for callback in observers.values {
            callback(event)
        }
    }
}

@MainActor
private final class BookEventRecorder {
    private(set) var events: [String] = []

    func record(_ event: BookProvidingEvent) {
        switch event {
        case .librarySyncing:
            events.append("syncing")
        case .librarySynced:
            events.append("synced")
        case .librarySyncFailed:
            events.append("syncFailed")
        case let .libraryChanged(totalCount):
            events.append("changed:\(totalCount)")
        case let .libraryDeleted(urls):
            events.append("deleted:\(urls.count)")
        case let .playbackStateChanged(url):
            events.append("playback:\(url?.lastPathComponent ?? "nil")")
        case .storageLocationChanged:
            events.append("storage")
        }
    }
}

@Suite(.serialized)
@MainActor
struct BookDatabaseProviderTests {
    @Test
    func unavailableStorageReturnsEmptyReadsAndRejectsWrites() async {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("BookDatabaseUnavailable-\(UUID().uuidString)", isDirectory: true)
        let storage = BookTestStorageProvider(storageRoot: nil, databaseRoot: root)
        let provider = BookDatabaseProvider(storage: storage)
        defer {
            provider.shutdown()
            try? FileManager.default.removeItem(at: root)
        }

        #expect(provider.bookDisk == nil)
        #expect(!provider.isAvailable)
        #expect(provider.databaseRoot == root)
        #expect(await provider.totalCount() == 0)
        #expect(await provider.books(reason: "unavailable").isEmpty)
        #expect(await provider.coverData(for: URL(fileURLWithPath: "/missing/book.mp3")) == nil)
        #expect(await provider.playbackState(for: URL(fileURLWithPath: "/missing/book.mp3")) == nil)

        await #expect(throws: BookPluginError.self) {
            try await provider.syncImportedItems([URL(fileURLWithPath: "/missing/book.mp3")])
        }
        await #expect(throws: BookPluginError.self) {
            try await provider.savePlaybackState(
                for: URL(fileURLWithPath: "/missing/book.mp3"),
                currentURL: nil,
                time: nil
            )
        }

        #expect(storage.activeObserverCount == 1)
        provider.shutdown()
        #expect(storage.activeObserverCount == 0)
    }

    @Test
    func librarySyncPlaybackStateAndStorageChangesUseCurrentRepository() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("BookDatabaseProvider-\(UUID().uuidString)", isDirectory: true)
        let firstStorageRoot = root.appendingPathComponent("First", isDirectory: true)
        let secondStorageRoot = root.appendingPathComponent("Second", isDirectory: true)
        let firstDisk = firstStorageRoot.appendingPathComponent(BookPluginInfo.dirName, isDirectory: true)
        let secondDisk = secondStorageRoot.appendingPathComponent(BookPluginInfo.dirName, isDirectory: true)
        try FileManager.default.createDirectory(at: firstDisk, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: secondDisk, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        // 去抖时间戳写入的是 `UserDefaults.standard`——进程级全局状态。
        // 这里改为一份隔离的 suite：不读写开发者的真实偏好，断言结论
        // 也不依赖「运行测试前那台机器上留了什么」。
        let suiteName = "BookDatabaseProviderTests-\(UUID().uuidString)"
        let isolatedDefaults = UserDefaults(suiteName: suiteName)!
        isolatedDefaults.removePersistentDomain(forName: suiteName)
        defer { isolatedDefaults.removePersistentDomain(forName: suiteName) }

        let firstBook = firstDisk.appendingPathComponent("first.mp3")
        let importedBook = firstDisk.appendingPathComponent("imported.m4b")
        let secondBook = secondDisk.appendingPathComponent("second.aac")
        try Data([0x01, 0x02]).write(to: firstBook)
        try Data([0x05, 0x06]).write(to: secondBook)

        let storage = BookTestStorageProvider(storageRoot: firstStorageRoot, databaseRoot: root.appendingPathComponent("FallbackDB"))
        let provider = BookDatabaseProvider(
            storage: storage,
            bookSettings: BookSettingRepo(
                preferences: PreferenceStore(
                    defaults: isolatedDefaults,
                    cloud: InMemoryCloudKeyValueStore()
                )
            )
        )
        defer { provider.shutdown() }

        #expect(provider.isAvailable)
        let initialBooks = await provider.books(reason: "initial-sync")
        #expect(canonicalBookPaths(initialBooks.map(\.url)) == canonicalBookPaths([firstBook]))
        #expect(await provider.totalCount() == 1)
        #expect(await provider.coverData(for: firstBook) == nil)
        #expect(await provider.playbackState(for: firstBook) == nil)

        try Data([0x03, 0x04]).write(to: importedBook)
        try await provider.syncImportedItems([importedBook])
        let importedBooks = await provider.books(reason: "after-import")
        #expect(canonicalBookPaths(importedBooks.map(\.url)) == canonicalBookPaths([firstBook, importedBook]))
        #expect(await provider.totalCount() == 2)

        let chapter = firstDisk.appendingPathComponent("chapter.mp3")
        try await provider.savePlaybackState(for: firstBook, currentURL: chapter, time: 12.5)
        #expect(await provider.playbackState(for: firstBook) == BookPlaybackStateDTO(currentURL: chapter, time: 12.5))

        storage.updateStorageRoot(secondStorageRoot)
        let switchedBooks = await provider.books(reason: "after-storage-change")
        #expect(canonicalBookPaths(switchedBooks.map(\.url)) == canonicalBookPaths([secondBook]))
        #expect(await provider.totalCount() == 1)
        #expect(await provider.playbackState(for: firstBook) == nil)

        provider.shutdown()
        #expect(storage.activeObserverCount == 0)
    }

    @Test
    func providerPublishesTypedDatabaseAndStorageEventsAndCancelsCleanly() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("BookDatabaseObserver-\(UUID().uuidString)", isDirectory: true)
        let storageRoot = root.appendingPathComponent("Documents", isDirectory: true)
        let disk = storageRoot.appendingPathComponent(BookPluginInfo.dirName, isDirectory: true)
        try FileManager.default.createDirectory(at: disk, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let storage = BookTestStorageProvider(storageRoot: storageRoot, databaseRoot: root.appendingPathComponent("Database"))
        let provider = BookDatabaseProvider(storage: storage)
        defer { provider.shutdown() }
        let recorder = BookEventRecorder()
        let observer = provider.addObserver { event in
            recorder.record(event)
        }
        let book = disk.appendingPathComponent("novel.mp3")
        let chapter = disk.appendingPathComponent("chapter.mp3")
        try Data([0x01, 0x02]).write(to: book)

        try await provider.syncImportedItems([book])
        try await provider.savePlaybackState(for: book, currentURL: chapter, time: 12)
        storage.setStorageLocation(.local)

        let expectedEvents: Set<String> = ["syncing", "changed:1", "playback:novel.mp3", "storage"]
        await DeterministicWait.expect(
            "expectedEvents 应为 recorder.events 的子集",
            timeout: 2.0
        ) { !expectedEvents.isSubset(of: Set(recorder.events)) }

        #expect(expectedEvents.isSubset(of: Set(recorder.events)))

        observer.cancel()
        let eventCountAfterCancellation = recorder.events.count
        storage.resetStorageLocation()
        try await Task.sleep(nanoseconds: 30_000_000)

        #expect(recorder.events.count == eventCountAfterCancellation)
        provider.shutdown()
        try? FileManager.default.removeItem(at: root)
    }

    @Test
    func inFlightReadCannotOverwriteTheRepositoryOfANewStorageRoot() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("BookDatabaseStaleRead-\(UUID().uuidString)", isDirectory: true)
        let firstStorageRoot = root.appendingPathComponent("First", isDirectory: true)
        let secondStorageRoot = root.appendingPathComponent("Second", isDirectory: true)
        let firstDisk = firstStorageRoot.appendingPathComponent(BookPluginInfo.dirName, isDirectory: true)
        let secondDisk = secondStorageRoot.appendingPathComponent(BookPluginInfo.dirName, isDirectory: true)
        try FileManager.default.createDirectory(at: firstDisk, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: secondDisk, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let firstBook = firstDisk.appendingPathComponent("first.mp3")
        let secondBook = secondDisk.appendingPathComponent("second.mp3")
        try Data([0x01]).write(to: firstBook)
        try Data([0x02]).write(to: secondBook)

        let storage = BookTestStorageProvider(storageRoot: firstStorageRoot, databaseRoot: root.appendingPathComponent("Database"))
        let provider = BookDatabaseProvider(storage: storage)
        defer { provider.shutdown() }

        // 读取会触发一次异步的仓库构造；构造尚未落回缓存时切换根目录。
        // 旧构造即使随后完成，也必须自行作废，不能覆盖新根目录的缓存。
        let staleRead = Task { await provider.books(reason: "in-flight") }
        await Task.yield()
        storage.updateStorageRoot(secondStorageRoot)
        _ = await staleRead.value

        let books = await provider.books(reason: "after-switch")
        #expect(canonicalBookPaths(books.map(\.url)) == canonicalBookPaths([secondBook]))
        #expect(await provider.totalCount() == 1)

        // 再读一次：缓存不能被任何在途构造回写成旧根目录。
        let again = await provider.books(reason: "after-switch-again")
        #expect(canonicalBookPaths(again.map(\.url)) == canonicalBookPaths([secondBook]))
    }

    @Test
    func pluginLifecycleSkipsRegistrationUntilStorageIsAvailable() async throws {
        let kernel = KernelCoreContainer()
        let plugin = BookDBDataPlugin()

        try await plugin.onBootAsync(kernel: kernel)
        try await plugin.onReadyAsync(kernel: kernel)
        #expect(kernel.resolveProvider(BookDatabaseProviding.self) == nil)

        try await plugin.onEnable(kernel: kernel)
        #expect(kernel.resolveProvider(BookDatabaseProviding.self) == nil)

        try await plugin.onDisable(kernel: kernel)
        try await plugin.onShutdownAsync(kernel: kernel)
        #expect(kernel.resolveProvider(BookDatabaseProviding.self) == nil)
    }

    @Test
    func pluginLifecycleRegistersAndRemovesProviderWhenStorageIsAvailable() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("BookDatabasePluginLifecycle-\(UUID().uuidString)", isDirectory: true)
        let storageRoot = root.appendingPathComponent("Documents", isDirectory: true)
        try FileManager.default.createDirectory(at: storageRoot, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let storage = BookTestStorageProvider(storageRoot: storageRoot, databaseRoot: root.appendingPathComponent("Database"))
        let kernel = KernelCoreContainer()
        try kernel.registerProvider((any StorageProviding).self, storage)
        let plugin = BookDBDataPlugin()

        try await plugin.onBootAsync(kernel: kernel)
        let initialProvider = try #require(kernel.resolveProvider(BookDatabaseProviding.self))
        try await plugin.onReadyAsync(kernel: kernel)
        #expect(kernel.resolveProvider(BookDatabaseProviding.self) as AnyObject? === initialProvider)
        #expect(storage.activeObserverCount == 1)

        try await plugin.onDisable(kernel: kernel)
        #expect(kernel.resolveProvider(BookDatabaseProviding.self) == nil)
        #expect(storage.activeObserverCount == 0)

        try await plugin.onEnable(kernel: kernel)
        #expect(kernel.resolveProvider(BookDatabaseProviding.self) != nil)
        #expect(storage.activeObserverCount == 1)

        try await plugin.onShutdownAsync(kernel: kernel)
        #expect(kernel.resolveProvider(BookDatabaseProviding.self) == nil)
        #expect(storage.activeObserverCount == 0)
    }

    @Test
    func failedProviderRegistrationDoesNotStealOrLeakExistingProvider() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("BookDatabaseDuplicateProvider-\(UUID().uuidString)", isDirectory: true)
        let storageRoot = root.appendingPathComponent("Documents", isDirectory: true)
        try FileManager.default.createDirectory(at: storageRoot, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let storage = BookTestStorageProvider(storageRoot: storageRoot, databaseRoot: root.appendingPathComponent("Database"))
        let existingProvider = BookDatabaseProvider(storage: storage)
        let kernel = KernelCoreContainer()
        try kernel.registerProvider((any StorageProviding).self, storage)
        try kernel.registerProvider(BookDatabaseProviding.self, existingProvider)
        let plugin = BookDBDataPlugin()

        await #expect(throws: KernelCoreError.self) {
            try await plugin.onBootAsync(kernel: kernel)
        }
        #expect(storage.activeObserverCount == 1)

        try await plugin.onShutdownAsync(kernel: kernel)
        #expect(kernel.resolveProvider(BookDatabaseProviding.self) as AnyObject? === existingProvider)
        #expect(storage.activeObserverCount == 1)

        kernel.unregisterProvider(BookDatabaseProviding.self)
        existingProvider.shutdown()
        #expect(storage.activeObserverCount == 0)
    }

    /// 回归 #143：库文件损坏时 `books()` 退回空列表，但必须报告「打不开」，
    /// 不能被视图当成「书库是空的」。
    @Test
    func corruptedDatabaseReportsOpenFailureInsteadOfEmptyLibrary() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("BookDatabaseCorruptDB-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let suiteName = "BookDatabaseCorruptTests-\(UUID().uuidString)"
        let isolatedDefaults = UserDefaults(suiteName: suiteName)!
        isolatedDefaults.removePersistentDomain(forName: suiteName)
        defer { isolatedDefaults.removePersistentDomain(forName: suiteName) }

        let storage = BookTestStorageProvider(
            storageRoot: root,
            databaseRoot: root.appendingPathComponent("Database", isDirectory: true)
        )
        let pluginDirectory = storage.pluginDataDirectory(for: "com.coffic.cisum.plugin.book-db-data")
        try Data("not a sqlite database".utf8)
            .write(to: pluginDirectory.appendingPathComponent("books.db"))

        let provider = BookDatabaseProvider(
            storage: storage,
            bookSettings: BookSettingRepo(
                preferences: PreferenceStore(
                    defaults: isolatedDefaults,
                    cloud: InMemoryCloudKeyValueStore()
                )
            )
        )
        defer { provider.shutdown() }

        #expect(provider.isAvailable)
        #expect(await provider.books(reason: "corrupt").isEmpty)
        #expect(provider.repositoryOpenErrorDescription != nil)
    }
}
