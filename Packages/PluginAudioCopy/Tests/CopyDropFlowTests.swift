#if os(macOS)
import Foundation
import ProviderAudioLibrary
import SwiftData
import SwiftUI
import Testing
import UniformTypeIdentifiers
@testable import PluginAudioCopy

/// 触及 `AudioCopyService` 静态装配状态的测试。
///
/// 这些状态是进程级单例：并行执行时，一个测试注入的能力会被另一个测试读到，
/// 因此整组串行。
@Suite(.serialized)
@MainActor
struct AudioCopyServiceStateTests {
    /// 未注入库能力时，限额检查应放行而不是崩溃。
    @Test func copyLimitAllowsWhenLibraryCapabilityMissing() async {
        #expect(await AudioCopyService.isOutOfLimit() == false)
    }

    /// 未注入库能力时按请求数原样返回。
    @Test func allowedTaskCountPassesThroughWithoutLibrary() async {
        #expect(await AudioCopyService.allowedTaskCount(requestedTaskCount: 7) == 7)
        #expect(await AudioCopyService.allowedTaskCount(requestedTaskCount: 0) == 0)
    }

    /// 安装复制状态应保持幂等：重复调用复用同一 ViewModel，
    /// 否则界面上会出现两份互不同步的状态。
    @Test func installCopyStateIsIdempotent() {
        AudioCopyService.installCopyState()
        let first = AudioCopyService.copyViewModel
        AudioCopyService.installCopyState()
        #expect(AudioCopyService.copyViewModel === first)
    }

    /// 未装配时取状态视图不得崩溃。
    @Test func stateViewIsAvailableEvenBeforeConfiguration() {
        AudioCopyService.copyViewModel = nil
        _ = AudioCopyService.getStateView()
        // 不崩溃即为通过
    }

    /// 回归：部分放行时，放行的部分必须继续走复制流程。
    ///
    /// 旧实现在撞限分支里无条件 `return false`：提示「已加入 N 个文件」，
    /// 却一个复制任务都没有创建，用户看到成功提示却什么都没发生。
    @Test func partialCapacityAdmissionStillQueuesAdmittedSources() async throws {
        let fixture = try CopyDropFixture(libraryCount: AudioPluginInfo.maxAudioCount - 1)
        defer { fixture.tearDown() }

        let didDrop = await fixture.view.onDrop(fixture.providers)

        #expect(didDrop)
        let tasks = await fixture.db.allCopyTaskDTOs()
        #expect(tasks.count == 1, "放行的 1 个文件必须入队复制")
    }

    /// 一个都放行不了时才终止：不得创建任何任务。
    @Test func fullCapacityRejectionQueuesNothing() async throws {
        let fixture = try CopyDropFixture(libraryCount: AudioPluginInfo.maxAudioCount)
        defer { fixture.tearDown() }

        let didDrop = await fixture.view.onDrop(fixture.providers)

        #expect(!didDrop)
        let tasks = await fixture.db.allCopyTaskDTOs()
        #expect(tasks.isEmpty)
    }

    /// 容器在后台打开并缓存：并发/连续调用复用同一数据库与 worker。
    @Test func containerOpeningIsCachedAcrossCalls() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("cisum-copy-container-\(UUID().uuidString)", isDirectory: true)
        let pluginDirectory = root.appendingPathComponent("com.coffic.cisum.plugin.copy", isDirectory: true)
        try FileManager.default.createDirectory(at: pluginDirectory, withIntermediateDirectories: true)
        // 目标目录已有内容时目录迁移直接跳过，测试不会触碰真实应用数据目录。
        try Data("marker".utf8).write(to: pluginDirectory.appendingPathComponent("marker"))

        AudioCopyService.container = nil
        AudioCopyService.db = nil
        AudioCopyService.worker = nil
        AudioCopyService.storage = StubCopyStorage(pluginDirectory: pluginDirectory)
        defer {
            AudioCopyService.container = nil
            AudioCopyService.db = nil
            AudioCopyService.worker = nil
            AudioCopyService.storage = nil
            try? FileManager.default.removeItem(at: root)
        }

        let first = await AudioCopyService.getDB()
        let second = await AudioCopyService.getDB()

        #expect(first != nil)
        #expect(first === second)
        #expect(FileManager.default.fileExists(
            atPath: pluginDirectory.appendingPathComponent("copy_db.db").path
        ))

        let firstWorker = await AudioCopyService.getWorker()
        let secondWorker = await AudioCopyService.getWorker()
        #expect(firstWorker != nil)
        #expect(firstWorker === secondWorker)
    }

    /// 打开失败不缓存：下次调用仍会重试，而不是永久卡在失败状态。
    @Test func containerOpeningFailureIsRetried() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("cisum-copy-retry-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let pluginPath = root.appendingPathComponent("blocked")
        // 同名普通文件占位：目标目录无法创建，容器打开必然失败。
        try Data("blocked".utf8).write(to: pluginPath)

        AudioCopyService.container = nil
        AudioCopyService.db = nil
        AudioCopyService.worker = nil
        AudioCopyService.storage = StubCopyStorage(pluginDirectory: pluginPath)
        defer {
            AudioCopyService.container = nil
            AudioCopyService.db = nil
            AudioCopyService.worker = nil
            AudioCopyService.storage = nil
            try? FileManager.default.removeItem(at: root)
        }

        #expect(await AudioCopyService.getDB() == nil)

        try FileManager.default.removeItem(at: pluginPath)
        try FileManager.default.createDirectory(at: pluginPath, withIntermediateDirectories: true)
        try Data("marker".utf8).write(to: pluginPath.appendingPathComponent("marker"))

        #expect(await AudioCopyService.getDB() != nil)
    }
}

// MARK: - 夹具

/// 一次拖放的装配：临时源文件、内存数据库与注入到 `AudioCopyService` 的能力。
@MainActor
private struct CopyDropFixture {
    let view: CopyRootView<EmptyView>
    let db: CopyDB
    let providers: [NSItemProvider]

    private let root: URL

    init(libraryCount: Int) throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("cisum-copy-drop-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)

        let first = root.appendingPathComponent("first.mp3")
        let second = root.appendingPathComponent("second.mp3")
        try Data("audio".utf8).write(to: first)
        try Data("audio".utf8).write(to: second)

        let repository = root.appendingPathComponent("repo", isDirectory: true)
        try FileManager.default.createDirectory(at: repository, withIntermediateDirectories: true)

        let schema = Schema([CopyTask.self])
        let container = try ModelContainer(
            for: schema,
            configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)]
        )
        db = CopyDB(container, reason: "CopyDropFlowTests", verbose: false)

        let worker = CopyWorker(db: db, reason: "CopyDropFlowTests")
        // 这里只关心「放行的部分是否入队」，不让 worker 真的去复制。
        worker.running = true

        AudioCopyService.container = container
        AudioCopyService.db = db
        AudioCopyService.worker = worker
        AudioCopyService.library = StubCopyLibrary(disk: repository)
        AudioCopyService.capacity = StubAudioCopyCapacity(libraryCount: libraryCount)
        AudioCopyService.purchase = StubCopyPurchase()

        view = CopyRootView { EmptyView() }
        providers = [first, second].map { url in
            let provider = NSItemProvider()
            provider.registerDataRepresentation(
                forTypeIdentifier: UTType.fileURL.identifier,
                visibility: .all
            ) { completion in
                completion(url.dataRepresentation, nil)
                return nil
            }
            return provider
        }
    }

    func tearDown() {
        AudioCopyService.container = nil
        AudioCopyService.db = nil
        AudioCopyService.worker = nil
        AudioCopyService.library = nil
        AudioCopyService.capacity = nil
        AudioCopyService.purchase = nil
        try? FileManager.default.removeItem(at: root)
    }
}

@MainActor
private final class StubCopyLibrary: AudioCopyLibraryCapability {
    let audioDisk: URL?

    init(disk: URL?) {
        audioDisk = disk
    }

    func totalCount() async -> Int { 0 }
}

@MainActor
private final class StubCopyPurchase: AudioCopyPurchaseCapability {
    private(set) var presentCount = 0

    func presentPurchase() {
        presentCount += 1
    }
}

@MainActor
private final class StubCopyStorage: AudioCopyStorageCapability {
    let pluginDirectory: URL?

    init(pluginDirectory: URL?) {
        self.pluginDirectory = pluginDirectory
    }

    func pluginDataDirectory() -> URL? { pluginDirectory }

    func pluginDataDirectoryPath() -> URL? { pluginDirectory }
}
#endif
