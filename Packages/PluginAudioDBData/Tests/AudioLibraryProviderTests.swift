import MagicKit
import ProviderAudioNavigation
import ProviderAudioLibrary
import CisumProviderStorage
import Combine
import Foundation
import KernelCore
import ProviderPlugin
import KitAppEvents
import Testing
@testable import PluginAudioDBData

@MainActor
private final class TestStorageObserverHandle: StorageProvidingObserverHandle {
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
private final class TestStorageProvider: @preconcurrency StorageProviding {
    let objectWillChange = ObservableObjectPublisher()

    private(set) var currentStorageLocation: StorageLocation?
    private(set) var storageRoot: URL?
    private var fallbackDatabaseRoot: URL
    private var observers: [UUID: (StorageProvidingEvent) -> Void] = [:]

    init(storageRoot: URL?, databaseRoot: URL) {
        self.storageRoot = storageRoot
        self.fallbackDatabaseRoot = databaseRoot
        currentStorageLocation = storageRoot == nil ? nil : .local
    }

    var hasUsableStorageLocation: Bool { storageRoot != nil }
    var isICloudStorageAvailable: Bool { false }

    var databaseRoot: URL {
        storageRoot?.appendingPathComponent("database", isDirectory: true) ?? fallbackDatabaseRoot
    }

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
        return TestStorageObserverHandle { [weak self] in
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
private func expectHostNotConfigured(_ operation: @MainActor () async throws -> Void) async {
    do {
        try await operation()
        Issue.record("Expected AudioPluginError.hostNotConfigured")
    } catch let error as AudioPluginError {
        #expect(error.localizedDescription == AudioPluginError.hostNotConfigured.localizedDescription)
    } catch {
        Issue.record("Unexpected error: \(error.localizedDescription)")
    }
}

@MainActor
private func waitForLibraryNotifications() async {
    try? await Task.sleep(nanoseconds: 30_000_000)
}

@Suite(.serialized)
@MainActor
struct AudioLibraryProviderTests {
    /// 回归测试：旧版 `audio/` 目录必须被迁移到当前插件目录。
    ///
    /// 这是一个真实踩过的坑：迁移前先调用了 `pluginDataDirectory(for:)`，
    /// 而它**会创建目录**——于是「目标目录是否已存在」的判断恒为真，
    /// 迁移被静默跳过，旧目录原地留下，新目录变成空壳。
    ///
    /// 目录名改过两轮（`audio` → `AudioDBDataPlugin` → 反向 DNS），因此
    /// 这里同时验证**链式迁移**：从最早的历史目录一路搬到当前目录。
    @Test
    func legacyAudioDirectoryIsMigratedToPluginDirectory() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("AudioLibraryMigrationTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let databaseRoot = root.appendingPathComponent("Database", isDirectory: true)
        let legacyDirectory = databaseRoot.appendingPathComponent("audio", isDirectory: true)
        try FileManager.default.createDirectory(at: legacyDirectory, withIntermediateDirectories: true)
        // 用一个普通文件作为「旧数据」的标记。刻意**不**用 .db 后缀：
        // 迁移后 SwiftData 会尝试打开插件目录下的 `audio.db`，一个内容
        // 非法的假库会刷出一片 CoreData 报错噪声，掩盖真正的断言。
        try Data("legacy".utf8).write(to: legacyDirectory.appendingPathComponent("legacy-marker.bin"))

        let storage = TestStorageProvider(storageRoot: root, databaseRoot: databaseRoot)
        let provider = AudioLibraryProvider(storage: storage, entitlement: TestAudioDataEntitlement())
        defer { provider.shutdown() }

        // 触发仓库构建：迁移就在这条路径上发生。
        _ = await provider.currentRepository()

        let pluginID = "com.coffic.cisum.plugin.audio-db-data"
        let pluginDirectory = databaseRoot.appendingPathComponent(pluginID, isDirectory: true)
        #expect(
            !FileManager.default.fileExists(atPath: legacyDirectory.path),
            "旧目录应被迁移走，而不是原地留下"
        )
        #expect(
            FileManager.default.fileExists(atPath: pluginDirectory.appendingPathComponent("legacy-marker.bin").path),
            "旧目录里的数据应被搬到插件目录下"
        )
    }

    @Test
    func unavailableStorageReturnsEmptyResultsAndRejectsRequiredOperations() async {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("AudioLibraryUnavailableTests-\(UUID().uuidString)", isDirectory: true)
        let storage = TestStorageProvider(storageRoot: nil, databaseRoot: root)
        let provider = AudioLibraryProvider(storage: storage, entitlement: TestAudioDataEntitlement())
        defer {
            provider.shutdown()
            try? FileManager.default.removeItem(at: root)
        }

        #expect(provider.audioDisk == nil)
        #expect(provider.supportedExtensions == AudioPluginInfo.supportedExtensions)
        #expect(!provider.isAvailable)
        let repository = await provider.currentRepository()
        #expect(repository.map { _ in true } == nil)
        #expect(await provider.totalCount() == 0)
        #expect(await provider.allURLs(reason: "test").isEmpty)
        #expect(await provider.urls(offset: 0, limit: 10, reason: "test").isEmpty)
        #expect(!(await provider.contains(URL(fileURLWithPath: "/missing.mp3"))))
        var events: [AudioLibraryProvidingEvent] = []
        let observer = provider.addObserver { events.append($0) }
        #expect(events.isEmpty, "Unavailable storage must not be reported as an empty repository")

        await expectHostNotConfigured {
            try await provider.delete(urls: [], verbose: false)
        }
        await expectHostNotConfigured {
            try await provider.sortRandom(url: nil, reason: "test", verbose: false)
        }
        await expectHostNotConfigured {
            _ = try await provider.nextURL(after: nil, verbose: false)
        }
        await expectHostNotConfigured {
            _ = try await provider.previousURL(before: nil, verbose: false)
        }
        await expectHostNotConfigured {
            _ = try await provider.firstURL()
        }
        await expectHostNotConfigured {
            _ = try await provider.lastURL()
        }
        observer.cancel()
    }

    @Test
    func syncedLibrarySupportsQueriesNavigationSortingAndDeletion() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("AudioLibraryProviderTests-\(UUID().uuidString)", isDirectory: true)
        let storageRoot = root.appendingPathComponent("Documents", isDirectory: true)
        try FileManager.default.createDirectory(at: storageRoot, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let provider = AudioLibraryProvider(
            storage: TestStorageProvider(storageRoot: storageRoot, databaseRoot: root.appendingPathComponent("Database")),
            entitlement: TestAudioDataEntitlement()
        )
        defer { provider.shutdown() }

        let disk = try #require(provider.audioDisk)
        let first = disk.appendingPathComponent("01.mp3")
        let second = disk.appendingPathComponent("02.mp3")
        let unsupported = disk.appendingPathComponent("notes.txt")
        try Data([0x01]).write(to: first)
        try Data([0x02]).write(to: second)
        try Data([0x03]).write(to: unsupported)

        var receivedEvents: [String] = []
        let observer = provider.addObserver { event in
            switch event {
            case .syncing: receivedEvents.append("syncing")
            case let .synced(totalCount): receivedEvents.append("synced:\(totalCount)")
            case let .updated(totalCount): receivedEvents.append("updated:\(totalCount)")
            case let .deleted(urls, totalCount): receivedEvents.append("deleted:\(urls.count):\(totalCount)")
            case .repositoryEmpty: receivedEvents.append("repositoryEmpty")
            case .repositoryAvailabilityChanged: receivedEvents.append("repositoryAvailabilityChanged")
            case .sorting: receivedEvents.append("sorting")
            case .sortCompleted: receivedEvents.append("sortCompleted")
            case .capacityLimited(let dropped, let limit):
                receivedEvents.append("capacityLimited:\(dropped):\(limit)")
            }
        }

        await provider.sync(urls: [second, unsupported, first], verbose: false, isFirst: true)
        await waitForLibraryNotifications()

        #expect(provider.audioDisk == disk)
        #expect(await provider.totalCount() == 2)
        #expect(receivedEvents.first == "syncing")
        #expect(await provider.allURLs(reason: "test") == [first, second])
        #expect(await provider.urls(offset: -1, limit: 1, reason: "test") == [first])
        #expect(await provider.urls(offset: 1, limit: 1, reason: "test") == [second])
        #expect(await provider.contains(first))
        #expect(!(await provider.contains(unsupported)))
        #expect(try await provider.firstURL() == first)
        #expect(try await provider.lastURL() == second)
        #expect(try await provider.nextURL(after: first, verbose: false) == second)
        #expect(try await provider.nextURL(after: second, verbose: false) == nil)
        #expect(try await provider.previousURL(before: second, verbose: false) == first)
        #expect(try await provider.previousURL(before: first, verbose: false) == nil)

        await provider.sort(url: second, reason: "test")
        await waitForLibraryNotifications()
        #expect(await provider.allURLs(reason: "sorted") == [second, first])
        #expect(receivedEvents.contains("synced:2"))
        #expect(receivedEvents.contains("sorting"))
        #expect(receivedEvents.contains("sortCompleted"))

        await provider.sync(urls: [first, second], verbose: false, isFirst: false)
        await waitForLibraryNotifications()
        #expect(receivedEvents.contains("updated:2"))

        try await provider.sortRandom(url: second, reason: "test", verbose: false)
        #expect(await provider.allURLs(reason: "random") == [second, first])
        try await provider.delete(urls: [second], verbose: false)
        await waitForLibraryNotifications()

        #expect(!FileManager.default.fileExists(atPath: second.path))
        #expect(await provider.totalCount() == 1)
        #expect(await provider.allURLs(reason: "deleted") == [first])
        #expect(receivedEvents.contains("deleted:1:1"))
        observer.cancel()
    }

    @Test
    func emitsRepositoryEmptyAfterConfirmedEmptySyncAndWhenLastTrackIsDeleted() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("AudioLibraryEmptyEventTests-\(UUID().uuidString)", isDirectory: true)
        let storageRoot = root.appendingPathComponent("Documents", isDirectory: true)
        try FileManager.default.createDirectory(at: storageRoot, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let provider = AudioLibraryProvider(
            storage: TestStorageProvider(storageRoot: storageRoot, databaseRoot: root.appendingPathComponent("Database")),
            entitlement: TestAudioDataEntitlement()
        )
        defer { provider.shutdown() }

        var emptyEventCount = 0
        let observer = provider.addObserver { event in
            if case .repositoryEmpty = event { emptyEventCount += 1 }
        }

        await provider.sync(urls: [], verbose: false, isFirst: true)
        await waitForLibraryNotifications()
        #expect(emptyEventCount == 1)

        var lateObserverEmptyEventCount = 0
        let lateObserver = provider.addObserver { event in
            if case .repositoryEmpty = event { lateObserverEmptyEventCount += 1 }
        }
        #expect(lateObserverEmptyEventCount == 1, "A late observer should receive the confirmed empty state")

        let track = try #require(provider.audioDisk).appendingPathComponent("last-track.mp3")
        try Data([0x01, 0x02]).write(to: track)
        await provider.sync(urls: [track], verbose: false, isFirst: false)
        await waitForLibraryNotifications()
        #expect(await provider.totalCount() == 1)
        #expect(emptyEventCount == 1, "Non-empty updates must reset the empty-state edge")

        try await provider.delete(urls: [track], verbose: false)
        await waitForLibraryNotifications()
        #expect(await provider.totalCount() == 0)
        #expect(emptyEventCount == 2, "Deleting the final track should publish a new empty event")
        #expect(lateObserverEmptyEventCount == 2)

        observer.cancel()
        lateObserver.cancel()
    }

    @Test
    func storageAvailabilityChangesInvalidateRepositoryAndShutdownCancelsObserver() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("AudioLibraryStorageObserverTests-\(UUID().uuidString)", isDirectory: true)
        let firstStorageRoot = root.appendingPathComponent("First", isDirectory: true)
        let secondStorageRoot = root.appendingPathComponent("Second", isDirectory: true)
        let storage = TestStorageProvider(storageRoot: firstStorageRoot, databaseRoot: root.appendingPathComponent("FallbackDB"))
        let provider = AudioLibraryProvider(storage: storage, entitlement: TestAudioDataEntitlement())
        defer {
            provider.shutdown()
            try? FileManager.default.removeItem(at: root)
        }

        let firstRepository = try #require(await provider.currentRepository())
        #expect(storage.activeObserverCount == 1)
        var availabilityEvents = 0
        let availabilityObserver = provider.addObserver { event in
            if case .repositoryAvailabilityChanged = event { availabilityEvents += 1 }
        }
        storage.updateStorageRoot(secondStorageRoot)
        let secondRepository = try #require(await provider.currentRepository())

        #expect(firstRepository !== secondRepository)
        #expect(availabilityEvents > 0, "Storage changes should notify views to retry repository loading")
        #expect(await firstRepository.getStorageRoot() == firstStorageRoot.appendingPathComponent(AudioPluginInfo.effectiveDBDirName, isDirectory: true))
        #expect(await secondRepository.getStorageRoot() == secondStorageRoot.appendingPathComponent(AudioPluginInfo.effectiveDBDirName, isDirectory: true))

        provider.shutdown()
        availabilityObserver.cancel()
        #expect(storage.activeObserverCount == 0)
    }

    @Test
    func pluginLifecycleIndexesExistingAudioAndRegistersNavigation() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("AudioDBDataPluginLifecycle-\(UUID().uuidString)", isDirectory: true)
        let storageRoot = root.appendingPathComponent("Documents", isDirectory: true)
        try FileManager.default.createDirectory(at: storageRoot, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let storage = TestStorageProvider(storageRoot: storageRoot, databaseRoot: root.appendingPathComponent("Database"))
        let kernel = KernelCoreContainer()
        try kernel.registerProvider((any StorageProviding).self, storage)
        let plugin = AudioDBDataPlugin()
        let audioURL = storageRoot
            .appendingPathComponent(AudioPluginInfo.effectiveDBDirName, isDirectory: true)
            .appendingPathComponent("existing-track.mp3")
        try FileManager.default.createDirectory(
            at: audioURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try Data([0x01, 0x02]).write(to: audioURL)

        try await plugin.onBootAsync(kernel: kernel)
        try await plugin.onReadyAsync(kernel: kernel)

        let library = try #require(kernel.resolveProvider((any AudioLibraryProviding).self))
        let ordering = try #require(kernel.resolveProvider((any AudioLibraryOrderingProviding).self))
        let navigation = try #require(kernel.resolveProvider((any AudioTrackNavigationProviding).self))
        // 同一实例必须同时注册在两个协议键下：内核按协议类型精确查表。
        #expect((ordering as AnyObject) === (library as AnyObject))
        for _ in 0 ..< 100 {
            if await library.totalCount() >= 1 { break }
            try await Task.sleep(for: .milliseconds(20))
        }

        #expect(await library.totalCount() == 1)
        #expect(await library.contains(audioURL))
        let firstURL = try await navigation.firstURL()
        #expect(firstURL?.resolvingSymlinksInPath().standardizedFileURL.path == audioURL.resolvingSymlinksInPath().standardizedFileURL.path)
        #expect(storage.activeObserverCount == 2)

        let addedURL = audioURL.deletingLastPathComponent().appendingPathComponent("added-track.mp3")
        try Data([0x03, 0x04]).write(to: addedURL)
        await DeterministicWait.expect(
            "library.totalCount() 应等于 2",
            timeout: 2.0
        ) { await library.totalCount() == 2 }
        #expect(await library.contains(addedURL))
        #expect(await library.totalCount() == 2)

        try FileManager.default.removeItem(at: addedURL)
        await DeterministicWait.expect(
            "library.totalCount() 应等于 1",
            timeout: 2.0
        ) { await library.totalCount() == 1 }
        #expect(await library.totalCount() == 1)

        let switchedRoot = root.appendingPathComponent("SwitchedDocuments", isDirectory: true)
        let switchedAudioDisk = switchedRoot
            .appendingPathComponent(AudioPluginInfo.effectiveDBDirName, isDirectory: true)
        let switchedAudioURL = switchedAudioDisk.appendingPathComponent("switched-track.mp3")
        try FileManager.default.createDirectory(at: switchedAudioDisk, withIntermediateDirectories: true)
        try Data([0x05, 0x06]).write(to: switchedAudioURL)
        storage.updateStorageRoot(switchedRoot)

        for _ in 0..<100 {
            if await library.totalCount() == 1, await library.contains(switchedAudioURL) {
                break
            }
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        #expect(await library.totalCount() == 1)
        #expect(await library.contains(switchedAudioURL))

        try await plugin.onDisable(kernel: kernel)
        #expect(kernel.resolveProvider((any AudioLibraryProviding).self) == nil)
        #expect(kernel.resolveProvider((any AudioLibraryOrderingProviding).self) == nil)
        #expect(kernel.resolveProvider((any AudioTrackNavigationProviding).self) == nil)
        #expect(storage.activeObserverCount == 0)

        try await plugin.onEnable(kernel: kernel)
        let reenabledNavigation = try #require(kernel.resolveProvider((any AudioTrackNavigationProviding).self))
        await DeterministicWait.expect(
            "重启用后 totalCount() 应恢复非零",
            timeout: 2.0
        ) { await kernel.resolveProvider((any AudioLibraryProviding).self)?.totalCount() != 0 }
        #expect(await kernel.resolveProvider((any AudioLibraryProviding).self)?.totalCount() == 1)

        storage.updateStorageRoot(nil)
        await #expect(throws: AudioPluginError.self) {
            try await reenabledNavigation.nextURL(after: nil, verbose: false)
        }
        await #expect(throws: AudioPluginError.self) {
            try await reenabledNavigation.previousURL(before: nil, verbose: false)
        }
        await #expect(throws: AudioPluginError.self) {
            try await reenabledNavigation.firstURL()
        }
        await #expect(throws: AudioPluginError.self) {
            try await reenabledNavigation.lastURL()
        }

        try await plugin.onShutdownAsync(kernel: kernel)
        #expect(kernel.resolveProvider((any AudioLibraryProviding).self) == nil)
        #expect(kernel.resolveProvider((any AudioLibraryOrderingProviding).self) == nil)
        #expect(kernel.resolveProvider((any AudioTrackNavigationProviding).self) == nil)
        #expect(storage.activeObserverCount == 0)
    }

    @Test
    func navigationProviderIsInstalledAfterStorageArrivesBetweenBootAndReady() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("AudioDBDataLateStorage-\(UUID().uuidString)", isDirectory: true)
        let storageRoot = root.appendingPathComponent("Documents", isDirectory: true)
        let audioDisk = storageRoot.appendingPathComponent(AudioPluginInfo.effectiveDBDirName, isDirectory: true)
        let audioURL = audioDisk.appendingPathComponent("late-storage-track.mp3")
        try FileManager.default.createDirectory(at: audioDisk, withIntermediateDirectories: true)
        try Data([0x01, 0x02]).write(to: audioURL)
        defer { try? FileManager.default.removeItem(at: root) }

        let kernel = KernelCoreContainer()
        let plugin = AudioDBDataPlugin()
        try await plugin.onBootAsync(kernel: kernel)

        let storage = TestStorageProvider(
            storageRoot: storageRoot,
            databaseRoot: root.appendingPathComponent("Database")
        )
        try kernel.registerProvider((any StorageProviding).self, storage)
        try await plugin.onReadyAsync(kernel: kernel)

        let library = try #require(kernel.resolveProvider((any AudioLibraryProviding).self))
        let navigation = try #require(kernel.resolveProvider((any AudioTrackNavigationProviding).self))
        for _ in 0 ..< 100 {
            if await library.totalCount() >= 1 { break }
            try await Task.sleep(for: .milliseconds(20))
        }

        #expect(await library.contains(audioURL))
        let firstURL: URL?
        do {
            firstURL = try await navigation.firstURL()
        } catch {
            Issue.record("Navigation did not resolve through the ready library provider: \(error)")
            firstURL = nil
        }
        #expect(firstURL?.resolvingSymlinksInPath().standardizedFileURL.path == audioURL.resolvingSymlinksInPath().standardizedFileURL.path)

        try await plugin.onShutdownAsync(kernel: kernel)
        #expect(kernel.resolveProvider((any AudioLibraryProviding).self) == nil)
        #expect(kernel.resolveProvider((any AudioTrackNavigationProviding).self) == nil)
    }

    @Test
    func navigationProviderIsNotInstalledWhenStorageWasNeverInjected() async throws {
        let kernel = KernelCoreContainer()
        let plugin = AudioDBDataPlugin()

        try await plugin.onReadyAsync(kernel: kernel)

        #expect(kernel.resolveProvider((any AudioTrackNavigationProviding).self) == nil)

        try await plugin.onShutdownAsync(kernel: kernel)
        #expect(kernel.resolveProvider((any AudioTrackNavigationProviding).self) == nil)
        #expect(kernel.resolveProvider((any AudioLibraryProviding).self) == nil)
    }

    // MARK: - 存储世代

    /// 回归 #38：上一任存储根的仓库延迟送达的 `.synced(0)` 不得把当前仓库
    /// 的扫描结论改写成「空」——那会让非空仓库弹出空仓库引导。
    @Test
    func staleRepositoryEventsCannotRewriteCurrentScanState() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("AudioLibraryStaleEventTests-\(UUID().uuidString)", isDirectory: true)
        let firstRoot = root.appendingPathComponent("First", isDirectory: true)
        let secondRoot = root.appendingPathComponent("Second", isDirectory: true)
        try FileManager.default.createDirectory(at: firstRoot, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: secondRoot, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let storage = TestStorageProvider(storageRoot: firstRoot, databaseRoot: root.appendingPathComponent("Database"))
        let provider = AudioLibraryProvider(storage: storage, entitlement: TestAudioDataEntitlement())
        defer { provider.shutdown() }

        let staleRepository = try #require(await provider.currentRepository())

        storage.updateStorageRoot(secondRoot)
        _ = try #require(await provider.currentRepository())

        let secondDisk = try #require(provider.audioDisk)
        let track = secondDisk.appendingPathComponent("second-root.mp3")
        try Data([0x01]).write(to: track)
        await provider.sync(urls: [track], verbose: false, isFirst: true)
        await waitForLibraryNotifications()
        #expect(provider.repositoryScanState == .nonEmpty)

        // 旧根的仓库此时才完成一次空同步。
        await staleRepository.sync([], isFirst: true)
        await waitForLibraryNotifications()

        #expect(await provider.totalCount() == 1)
        #expect(provider.repositoryScanState == .nonEmpty)
    }

    /// 回归 #53：已经通过运行 ID 校验的旧监控事件，在存储根切换之后不得
    /// 把上一任根的快照应用到新仓库上——全量同步会删掉新库自己的索引行。
    @Test
    func staleGenerationSyncCannotOverwriteTheNewRepository() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("AudioLibraryStaleSyncTests-\(UUID().uuidString)", isDirectory: true)
        let firstRoot = root.appendingPathComponent("First", isDirectory: true)
        let secondRoot = root.appendingPathComponent("Second", isDirectory: true)
        try FileManager.default.createDirectory(at: firstRoot, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: secondRoot, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let storage = TestStorageProvider(storageRoot: firstRoot, databaseRoot: root.appendingPathComponent("Database"))
        let provider = AudioLibraryProvider(storage: storage, entitlement: TestAudioDataEntitlement())
        defer { provider.shutdown() }

        // 监控器启动时绑定的世代。
        let firstGeneration = provider.storageGeneration
        let firstDisk = try #require(provider.audioDisk)
        let firstTrack = firstDisk.appendingPathComponent("first-root.mp3")
        try Data([0x01]).write(to: firstTrack)

        // 存储根切换之后，旧监控器的事件才到达。
        storage.updateStorageRoot(secondRoot)
        let secondDisk = try #require(provider.audioDisk)
        let secondTrack = secondDisk.appendingPathComponent("second-root.mp3")
        try Data([0x02]).write(to: secondTrack)
        await provider.sync(urls: [secondTrack], verbose: false, isFirst: true)
        await waitForLibraryNotifications()
        #expect(await provider.allURLs(reason: "seeded") == [secondTrack])

        await provider.sync(
            urls: [firstTrack],
            verbose: false,
            isFirst: true,
            generation: firstGeneration
        )
        await waitForLibraryNotifications()

        #expect(await provider.allURLs(reason: "after-stale-sync") == [secondTrack])
    }

    /// 回归 #106：容量受限时的全量同步不得删除已有索引行。
    ///
    /// 兜底把快照截断成前 N 个之后，全量同步会把「不在快照里」的每一行删掉，
    /// 存量记录连同排序与喜欢状态一起丢失，而文件还在磁盘上。
    @Test
    func capacityLimitedFullSyncKeepsAlreadyIndexedRows() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("AudioLibraryCapacityFullSync-\(UUID().uuidString)", isDirectory: true)
        let storageRoot = root.appendingPathComponent("Documents", isDirectory: true)
        try FileManager.default.createDirectory(at: storageRoot, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let provider = AudioLibraryProvider(
            storage: TestStorageProvider(storageRoot: storageRoot, databaseRoot: root.appendingPathComponent("Database")),
            entitlement: TestAudioDataEntitlement(isCapacityLimited: true),
            capacityPolicy: .enforced(limit: 3)
        )
        defer { provider.shutdown() }

        let disk = try #require(provider.audioDisk)
        let tracks = (1 ... 5).map { disk.appendingPathComponent("0\($0).mp3") }
        for track in tracks {
            try Data([0x01]).write(to: track)
        }

        // 先在不限额状态下把 5 首全部入索引（付费期 / 旧版本遗留）。
        let unlimited = AudioLibraryProvider(
            storage: TestStorageProvider(storageRoot: storageRoot, databaseRoot: root.appendingPathComponent("Database")),
            entitlement: TestAudioDataEntitlement(isCapacityLimited: false),
            capacityPolicy: .enforced(limit: 3)
        )
        await unlimited.sync(urls: tracks, verbose: false, isFirst: true)
        await waitForLibraryNotifications()
        #expect(await unlimited.totalCount() == 5)
        unlimited.shutdown()

        // 权益失效后再做一次全量同步：存量 5 行必须一个不少。
        await provider.sync(urls: tracks, verbose: false, isFirst: true)
        await waitForLibraryNotifications()

        #expect(await provider.totalCount() == 5)
        #expect(await provider.allURLs(reason: "after-full-sync") == tracks)
    }

    /// 回归 #123：受额度挡下的文件留在磁盘上但没进索引；用户升级订阅后
    /// 必须立刻重新扫描把它们收进库，而不是等下一次目录变动。
    @Test
    func capacityRelaxedRescanIndexesBlockedFiles() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("AudioLibraryCapacityRelax-\(UUID().uuidString)", isDirectory: true)
        let storageRoot = root.appendingPathComponent("Documents", isDirectory: true)
        try FileManager.default.createDirectory(at: storageRoot, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let entitlement = TestAudioDataEntitlement(isCapacityLimited: true)
        let provider = AudioLibraryProvider(
            storage: TestStorageProvider(storageRoot: storageRoot, databaseRoot: root.appendingPathComponent("Database")),
            entitlement: entitlement,
            capacityPolicy: .enforced(limit: 2)
        )
        defer { provider.shutdown() }

        let disk = try #require(provider.audioDisk)
        let tracks = (1 ... 4).map { disk.appendingPathComponent("0\($0).mp3") }
        for track in tracks {
            try Data([0x01]).write(to: track)
        }

        var events: [AudioLibraryProvidingEvent] = []
        let observer = provider.addObserver { events.append($0) }

        await provider.sync(urls: tracks, verbose: false, isFirst: true)
        await waitForLibraryNotifications()
        #expect(await provider.totalCount() == 2)
        let reportedDrop = events.contains {
            if case let .capacityLimited(dropped, limit) = $0 { return dropped == 2 && limit == 2 }
            return false
        }
        #expect(reportedDrop, "超限文件被挡下时必须通知用户")

        // 用户升级：额度放开后应立即重扫索引全部文件。
        entitlement.relaxCapacityLimit()
        for _ in 0 ..< 50 {
            if await provider.totalCount() == 4 { break }
            try? await Task.sleep(nanoseconds: 40_000_000)
        }
        #expect(await provider.totalCount() == 4)
        observer.cancel()
    }

    /// 回归 #105：目录里的文件夹与非音频文件本来就会被索引层丢弃，
    /// 不能先占掉免费档额度。
    @Test
    func foldersAndUnsupportedFilesDoNotConsumeCapacitySlots() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("AudioLibraryCapacityFolders-\(UUID().uuidString)", isDirectory: true)
        let storageRoot = root.appendingPathComponent("Documents", isDirectory: true)
        try FileManager.default.createDirectory(at: storageRoot, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let provider = AudioLibraryProvider(
            storage: TestStorageProvider(storageRoot: storageRoot, databaseRoot: root.appendingPathComponent("Database")),
            entitlement: TestAudioDataEntitlement(isCapacityLimited: true),
            capacityPolicy: .enforced(limit: 2)
        )
        defer { provider.shutdown() }

        let disk = try #require(provider.audioDisk)
        let folder = disk.appendingPathComponent("Artist", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let notes = disk.appendingPathComponent("notes.txt")
        let first = disk.appendingPathComponent("01.mp3")
        let second = disk.appendingPathComponent("02.mp3")
        let third = disk.appendingPathComponent("03.mp3")
        try Data([0x01]).write(to: notes)
        for track in [first, second, third] {
            try Data([0x01]).write(to: track)
        }

        await provider.sync(urls: [folder, notes, first, second, third], verbose: false, isFirst: true)
        await waitForLibraryNotifications()

        #expect(await provider.totalCount() == 2)
        #expect(await provider.allURLs(reason: "capacity") == [first, second])
    }

    /// #34：自构建策略下免费档上限整体失效，完整仓库可以进索引。
    @Test
    func unlimitedCapacityPolicyIndexesTheWholeRepository() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("AudioLibraryUnlimitedPolicy-\(UUID().uuidString)", isDirectory: true)
        let storageRoot = root.appendingPathComponent("Documents", isDirectory: true)
        try FileManager.default.createDirectory(at: storageRoot, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let provider = AudioLibraryProvider(
            storage: TestStorageProvider(storageRoot: storageRoot, databaseRoot: root.appendingPathComponent("Database")),
            entitlement: TestAudioDataEntitlement(isCapacityLimited: true),
            capacityPolicy: .unlimited
        )
        defer { provider.shutdown() }

        let disk = try #require(provider.audioDisk)
        let tracks = (1 ... 120).map { disk.appendingPathComponent(String(format: "%03d.mp3", $0)) }
        for track in tracks {
            try Data([0x01]).write(to: track)
        }

        await provider.sync(urls: tracks, verbose: false, isFirst: true)
        await waitForLibraryNotifications()

        #expect(await provider.totalCount() == 120)
    }

    /// 回归 #143：库文件损坏时读取退回空结果，但必须报告「打不开」，
    /// 不能被当成「仓库是空的」。
    @Test
    func corruptedDatabaseReportsOpenFailureInsteadOfEmptyRepository() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("AudioLibraryCorruptDB-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let databaseRoot = root.appendingPathComponent("Database", isDirectory: true)
        let storage = TestStorageProvider(storageRoot: root, databaseRoot: databaseRoot)
        let pluginDirectory = storage.pluginDataDirectory(for: "com.coffic.cisum.plugin.audio-db-data")
        try Data("not a sqlite database".utf8)
            .write(to: pluginDirectory.appendingPathComponent("audio.db"))

        let provider = AudioLibraryProvider(storage: storage, entitlement: TestAudioDataEntitlement())
        defer { provider.shutdown() }

        #expect(provider.isAvailable)
        #expect(await provider.currentRepository() == nil)
        #expect(provider.repositoryOpenErrorDescription != nil)
        #expect(!provider.isRepositoryEmpty)
        #expect(provider.repositoryScanState == .unknown)

        var events: [AudioLibraryProvidingEvent] = []
        let observer = provider.addObserver { events.append($0) }
        #expect(await provider.totalCount() == 0)
        #expect(events.isEmpty, "打开失败不能被广播成空仓库")
        observer.cancel()
    }
}
