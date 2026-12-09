import Foundation
import ProviderAudioLibrary
import Testing
@testable import PluginAudioDBView

// MARK: - 导入容量准入

/// 导入前的容量准入：低于上限时全部放行。
@MainActor
@Test func importAdmissionAdmitsAllFilesBelowLimit() async {
    let capacity = StubImportCapacity(libraryCount: 10)
    let importer = makeImporter(capacity: capacity)

    let admitted = await importer.admit(urls: sampleURLs(count: 5))
    #expect(admitted.count == 5)
}

/// 超出上限时只放行额度内的部分。
@MainActor
@Test func importAdmissionPartiallyAdmitsWhenExceedingLimit() async {
    let capacity = StubImportCapacity(libraryCount: 98)
    let importer = makeImporter(capacity: capacity)

    let admitted = await importer.admit(urls: sampleURLs(count: 5))
    #expect(admitted.count == 2)
}

/// 已满时一个都进不去——这是绕过路径的关键守卫。
@MainActor
@Test func importAdmissionRejectsEverythingWhenFull() async {
    let capacity = StubImportCapacity(libraryCount: 100)
    let importer = makeImporter(capacity: capacity)

    let admitted = await importer.admit(urls: sampleURLs(count: 3))
    #expect(admitted.isEmpty)
}

/// 付费用户不受限制。
@MainActor
@Test func importAdmissionAdmitsEverythingForPaidUser() async {
    let capacity = StubImportCapacity(libraryCount: 500, isUnlimited: true)
    let importer = makeImporter(capacity: capacity)

    let admitted = await importer.admit(urls: sampleURLs(count: 50))
    #expect(admitted.count == 50)
}

/// 撞限时必须给出购买入口——这是付费链路的断点。
@MainActor
@Test func importAdmissionPresentsPurchaseWhenLimitReached() async {
    let capacity = StubImportCapacity(libraryCount: 100)
    let purchase = PurchaseSpy()
    let importer = makeImporter(capacity: capacity, purchase: purchase)

    _ = await importer.admit(urls: sampleURLs(count: 3))
    #expect(purchase.presentCount == 1)
}

/// 未撞限时不弹购买面板。
@MainActor
@Test func importAdmissionDoesNotPresentPurchaseBelowLimit() async {
    let capacity = StubImportCapacity(libraryCount: 10)
    let purchase = PurchaseSpy()
    let importer = makeImporter(capacity: capacity, purchase: purchase)

    _ = await importer.admit(urls: sampleURLs(count: 5))
    #expect(purchase.presentCount == 0)
}

// MARK: - 导入前的判定顺序

/// 回归：容量只由**可导入**的文件消耗，放行前缀也取自过滤后的数组。
///
/// 旧实现拿原始拖放数组去申请额度并截取前缀：不受支持的输入占掉名额，
/// 排在它们后面的受支持文件被静默丢弃，用户导入的文件比放行的还少。
@MainActor
@Test func importFilesAdmitsCapacityOnlyForImportableFiles() async throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("cisum-import-capacity-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }

    let notes = try makeFile(named: "notes.txt", in: root)
    let first = try makeFile(named: "first.mp3", in: root)
    let second = try makeFile(named: "second.mp3", in: root)
    let third = try makeFile(named: "third.mp3", in: root)
    let repository = root.appendingPathComponent("repo", isDirectory: true)

    let library = RecordingImportLibrary(audioDisk: repository)
    let toast = StubImportToast()
    let importer = AudioRepositoryImporter(
        library: library,
        audioDisk: { repository },
        supportedExtensions: AudioPluginInfo.supportedExtensions,
        toast: toast,
        capacity: StubImportCapacity(libraryCount: AudioPluginInfo.maxAudioCount - 2),
        purchase: PurchaseSpy()
    )

    await importer.importFiles([notes, first, second, third])

    // 剩 2 个额度：3 个可导入文件里放行 2 个，不受支持的 .txt 不占额度。
    #expect(library.syncedURLs.map(\.lastPathComponent) == ["first.mp3", "second.mp3"])
    #expect(toast.warnings.contains { $0.contains("Only 2 files were added") })
    #expect(toast.warnings.contains { $0.contains("not supported audio files") })
}

/// 回归：受支持的重复别名不产生「格式不受支持」的警告。
@MainActor
@Test func importFilesDoesNotWarnAboutSupportedDuplicates() async throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("cisum-import-duplicate-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }

    let song = try makeFile(named: "song.mp3", in: root)
    let alias = root.appendingPathComponent("alias.mp3")
    try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: song)
    let repository = root.appendingPathComponent("repo", isDirectory: true)

    let library = RecordingImportLibrary(audioDisk: repository)
    let toast = StubImportToast()
    let importer = AudioRepositoryImporter(
        library: library,
        audioDisk: { repository },
        supportedExtensions: AudioPluginInfo.supportedExtensions,
        toast: toast,
        capacity: StubImportCapacity(libraryCount: 0),
        purchase: PurchaseSpy()
    )

    await importer.importFiles([song, alias])

    #expect(library.syncedURLs.count == 1)
    #expect(!toast.warnings.contains { $0.contains("not supported audio files") })
}

// MARK: - 测试替身

/// 容量替身：可控的仓库计数。
@MainActor
final class StubImportCapacity: AudioLibraryCapacityCapability {
    var libraryCount: Int
    var isUnlimited: Bool

    init(libraryCount: Int, isUnlimited: Bool = false) {
        self.libraryCount = libraryCount
        self.isUnlimited = isUnlimited
    }

    func admit(requestedCount: Int, reservedCount: Int) async -> AudioCapacityAdmission {
        guard !isUnlimited else { return .admitted }
        guard requestedCount > 0 else { return .admitted }

        let remaining = max(0, AudioPluginInfo.maxAudioCount - libraryCount)
        let allowed = min(requestedCount, remaining)

        if allowed == requestedCount { return .admitted }
        if allowed == 0 { return .rejected }
        return .partiallyAdmitted(allowedCount: allowed)
    }

    var isCapacityUnlimited: Bool { isUnlimited }
    var freeTierFileLimit: Int { AudioPluginInfo.maxAudioCount }
}

/// 购买呈现替身：记录被请求了几次。
@MainActor
final class PurchaseSpy: AudioPurchasePresentingCapability {
    private(set) var presentCount = 0

    @discardableResult
    func presentPurchase() -> Bool {
        presentCount += 1
        return true
    }
}

// MARK: - 辅助

@MainActor
private func sampleURLs(count: Int) -> [URL] {
    (1 ... count).map { URL(fileURLWithPath: "/tmp/sample-\($0).mp3") }
}

@MainActor
private func makeFile(named name: String, in directory: URL) throws -> URL {
    let url = directory.appendingPathComponent(name)
    try Data("fake-audio".utf8).write(to: url)
    return url
}

/// 记录被同步进索引的文件：导入测试需要断言「到底导进去了哪几个」。
@MainActor
private final class RecordingImportLibrary: AudioLibraryCapability {
    let audioDisk: URL?
    var supportedExtensions: [String] { AudioPluginInfo.supportedExtensions }
    var isAvailable: Bool { true }
    private(set) var syncedURLs: [URL] = []

    init(audioDisk: URL?) {
        self.audioDisk = audioDisk
    }

    func totalCount() async -> Int { 0 }
    func allURLs(reason: String) async -> [URL] { [] }
    func urls(offset: Int, limit: Int, reason: String) async -> [URL] { [] }
    func delete(urls: [URL], verbose: Bool) async throws {}
    func sync(urls: [URL], verbose: Bool, isFirst: Bool) async { syncedURLs.append(contentsOf: urls) }

    @discardableResult
    func addObserver(
        _ callback: @escaping (AudioLibraryEvent) -> Void
    ) -> any AudioLibraryObserverHandle {
        StubAudioLibraryObserverHandle()
    }
}

@MainActor
private func makeImporter(
    capacity: any AudioLibraryCapacityCapability,
    purchase: any AudioPurchasePresentingCapability = PurchaseSpy()
) -> AudioRepositoryImporter {
    AudioRepositoryImporter(
        library: StubImportLibrary(),
        audioDisk: { nil },
        supportedExtensions: AudioPluginInfo.supportedExtensions,
        toast: StubImportToast(),
        capacity: capacity,
        purchase: purchase
    )
}

/// 音频库替身：导入测试不触碰真实仓库。
@MainActor
private final class StubImportLibrary: AudioLibraryCapability {
    var audioDisk: URL? { nil }
    var supportedExtensions: [String] { AudioPluginInfo.supportedExtensions }
    var isAvailable: Bool { false }

    func totalCount() async -> Int { 0 }
    func allURLs(reason: String) async -> [URL] { [] }
    func urls(offset: Int, limit: Int, reason: String) async -> [URL] { [] }
    func delete(urls: [URL], verbose: Bool) async throws {}
    func sync(urls: [URL], verbose: Bool, isFirst: Bool) async {}

    @discardableResult
    func addObserver(
        _ callback: @escaping (AudioLibraryEvent) -> Void
    ) -> any AudioLibraryObserverHandle {
        StubAudioLibraryObserverHandle()
    }
}

/// 空句柄：测试替身不派发事件。
@MainActor
private final class StubAudioLibraryObserverHandle: AudioLibraryObserverHandle {
    func cancel() {}
}

/// 提示替身：记录提示，不打扰测试输出。
@MainActor
private final class StubImportToast: AudioLibraryToastCapability {
    private(set) var errors: [String] = []
    private(set) var warnings: [String] = []

    func info(_ message: String) {}
    func error(_ message: String) { errors.append(message) }
    func warning(_ message: String) { warnings.append(message) }
}
