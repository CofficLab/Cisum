import ProviderAudioLibrary
import CisumProviderStorage
import Foundation
import MagicKit
import OSLog
import SwiftData

/// 容量筛选的结论：放行的 URL 与用于日志/提示的计数。
private struct CapacityAdmission: Sendable {
    let admitted: [URL]
    let candidateCount: Int
    let indexedCount: Int
}

/// 后台打开仓库存储的结果。
private enum RepositoryOpenOutcome: Sendable {
    case opened(ModelContainer)
    case failed(String)
}

/// 音频数据库 Provider：负责构造 `AudioRepo` 并暴露给视图层。
///
/// 由 `AudioDBDataPlugin` 在启动时创建并注册到内核；视图层插件通过
/// `AudioLibraryProviding` 协议使用它，不再自行构造数据库。
@MainActor
final class AudioLibraryProvider: AudioLibraryProviding, AudioLibraryOrderingProviding, SuperLog {
    nonisolated static let emoji = "💾"
    nonisolated static let verbose = false
    nonisolated static let logger = Logger(subsystem: "com.coffic.cisum", category: "plugin.audio-db-data")

    private let storage: any StorageProviding
    private var cachedRepo: AudioRepo?
    /// 正在后台打开的仓库任务；并发调用共用同一次打开，避免重复构造容器。
    private var repositoryOpenTask: (
        id: UUID,
        generation: AudioStorageGeneration,
        task: Task<RepositoryOpenOutcome, Never>
    )?
    private var isShutDown = false

    /// 订阅权益能力：数据层据此判断本次同步是否受容量限制。
    ///
    /// 惰性解析商店 Provider（boot 顺序不固定）；未就绪时按「受限」处理，
    /// 宁可先挡住超限文件，也不要让免费用户绕过上限。
    private let entitlement: any AudioDataEntitlementCapability

    /// 本构建的容量策略：自构建默认不限，发布构建保留免费档上限。
    private let capacityPolicy: AudioCapacityPolicy

    private var storageObserver: AudioStorageObserver?
    /// 权益监听：免费额度挡下的文件必须在上限放开后重新索引进库。
    private var entitlementHandle: (any AudioDataEntitlementObserverHandle)?
    /// 上一次看到的容量限制结论，用于识别「受限 → 不受限」的升级时刻。
    private var wasCapacityLimited: Bool
    private var observers: [WeakAudioLibraryObserver] = []
    private var repositoryIsKnownEmpty: Bool?

    /// 最近一次容器打开失败的原因；成功打开后清空。
    private(set) var repositoryOpenErrorDescription: String?

    /// 上一次读到的存储根；用于惰性推进世代。
    private var lastKnownStorageRoot: URL?
    private var generationValue: UInt64 = 0

    init(
        storage: any StorageProviding,
        entitlement: any AudioDataEntitlementCapability,
        capacityPolicy: AudioCapacityPolicy = .buildDefault
    ) {
        self.storage = storage
        self.entitlement = entitlement
        self.capacityPolicy = capacityPolicy
        self.wasCapacityLimited = entitlement.isCapacityLimited
        storageObserver = AudioStorageObserver(
            storage: AudioDataStorageCapabilityAdapter(storage: storage)
        ) { [weak self] _ in
            self?.invalidateRepository()
        }
        entitlementHandle = entitlement.addObserver { [weak self] _ in
            Task { @MainActor in self?.handleEntitlementChange() }
        }
    }

    func shutdown() {
        isShutDown = true
        repositoryOpenTask?.task.cancel()
        repositoryOpenTask = nil
        storageObserver?.cancel()
        storageObserver = nil
        entitlementHandle?.cancel()
        entitlementHandle = nil
        observers.removeAll()
        cachedRepo = nil
        repositoryIsKnownEmpty = nil
        repositoryOpenErrorDescription = nil
    }

    // MARK: - Storage generation

    /// 当前存储根的世代令牌。
    ///
    /// 世代在**读取时**按存储根比对推进，而不是等存储观察者回调——观察者的
    /// 触发顺序不受控（数据层与插件入口各订阅一次），靠回调推进会让「已经
    /// 换根」与「世代已推进」之间出现一段谁也说不清的窗口。读取时推进则
    /// 不存在这个窗口：任何一次复核看到的都是当下的真值。
    var storageGeneration: AudioStorageGeneration {
        let root = storage.storageRoot
        if root != lastKnownStorageRoot {
            lastKnownStorageRoot = root
            generationValue &+= 1
        }
        return AudioStorageGeneration(rawValue: generationValue)
    }

    /// 复核一个绑定到某个世代的操作是否仍然有效。
    private func isCurrent(_ generation: AudioStorageGeneration) -> Bool {
        storageGeneration == generation
    }

    // MARK: - AudioLibraryProviding

    private var repository: AudioRepo? {
        get async {
            while true {
                guard !isShutDown else { return nil }
                if let cachedRepo {
                    return cachedRepo
                }
                let taskID: UUID
                let generation: AudioStorageGeneration
                let task: Task<RepositoryOpenOutcome, Never>

                if let pending = repositoryOpenTask {
                    taskID = pending.id
                    generation = pending.generation
                    task = pending.task
                } else {
                    let pluginID = "com.coffic.cisum.plugin.audio-db-data"
                    // 迁移只依赖 databaseRoot，不能放在 storageRoot 的 guard 之后：
                    // 升级后首次启动存储位置尚未确定时也要把旧目录搬好。
                    let databaseRoot = storage.databaseRoot
                    guard audioDisk != nil else { return nil }
                    // 只解析路径、不创建目录：迁移必须在目标目录被创建之前执行。
                    let databaseURL = storage.pluginDataDirectoryPath(for: pluginID)
                        .appendingPathComponent("audio.db", isDirectory: false)
                    let legacyDirectoryNames = PluginDataDirectoryHistory.legacyDirectoryNames(for: pluginID)
                    generation = storageGeneration

                    // 目录迁移与 SwiftData 容器构造都是同步文件 I/O / 解码，
                    // 留在主线程上会直接卡住启动后的 UI。
                    taskID = UUID()
                    task = Task.detached(priority: .userInitiated) {
                        Self.openRepositoryStorage(
                            legacyDirectoryNames: legacyDirectoryNames,
                            pluginID: pluginID,
                            dataRootDirectory: databaseRoot,
                            databaseURL: databaseURL
                        )
                    }
                    repositoryOpenTask = (id: taskID, generation: generation, task: task)
                }

                let outcome = await task.value

                // 先摘掉自己等待的任务再判断结果是否可用：过期任务若留在共享
                // 状态里，后续调用会反复 await 一个已完成的任务并 `continue`，
                // 形成空转死循环。
                if repositoryOpenTask?.id == taskID {
                    repositoryOpenTask = nil
                }
                // 等待期间存储位置可能已切换（世代推进 / 任务被取消）：
                // 这份结果属于上一任存储根，丢弃后按当前根重新解析。
                guard !isShutDown, isCurrent(generation) else {
                    continue
                }
                // 并发等待者里先恢复的那位可能已经建好了仓库。
                if let cachedRepo {
                    return cachedRepo
                }

                switch outcome {
                case let .opened(container):
                    guard let disk = audioDisk else { return nil }
                    repositoryOpenErrorDescription = nil
                    let repo = try? AudioRepo(
                        container: container,
                        disk: disk,
                        reason: "AudioDBDataPlugin",
                        eventHandler: { [weak self] event in
                            await MainActor.run { self?.notify(event, generation: generation) }
                        }
                    )
                    cachedRepo = repo
                    return repo
                case let .failed(description):
                    repositoryOpenErrorDescription = description
                    return nil
                }
            }
        }
    }

    /// 在通用执行器上迁移旧目录并打开 SwiftData 容器。
    ///
    /// 迁移旧目录（audio → AudioDBDataPlugin → 当前 id）必须在目标目录
    /// 被创建之前执行，否则「目标是否已存在」的判断恒为真，迁移永远跳过。
    private nonisolated static func openRepositoryStorage(
        legacyDirectoryNames: [String],
        pluginID: String,
        dataRootDirectory: URL,
        databaseURL: URL
    ) -> RepositoryOpenOutcome {
        PluginDataDirectoryMigration.migrate(
            legacyDirectoryNames: legacyDirectoryNames,
            pluginID: pluginID,
            dataRootDirectory: dataRootDirectory
        )
        do {
            try FileManager.default.createDirectory(
                at: databaseURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            let container = try AudioConfigRepo.getContainer(databaseURL: databaseURL)
            return .opened(container)
        } catch {
            os_log(
                .error,
                "💾 音频数据库打开失败 \(databaseURL.path): \(error.localizedDescription)"
            )
            return .failed(error.localizedDescription)
        }
    }

    func currentRepository() async -> AudioRepo? {
        await repository
    }

    var audioDisk: URL? {
        guard let root = storage.storageRoot else { return nil }
        return try? root
            .appendingPathComponent(AudioPluginInfo.effectiveDBDirName, isDirectory: true)
            .ensureDirectory()
    }

    var supportedExtensions: [String] {
        AudioPluginInfo.supportedExtensions
    }

    var isAvailable: Bool {
        audioDisk != nil
    }

    /// 仓库是否确认为空：结论来自扫描状态本身。
    ///
    /// `repositoryIsKnownEmpty` 是三态：`nil` 表示还没扫过（不知道），
    /// `true` 表示扫完了且确认为空。只有 `true` 才算「仓库是空的」——
    /// 未扫描时数据库里同样没有记录，那不是空仓库的证据。
    var isRepositoryEmpty: Bool {
        repositoryIsKnownEmpty == true
    }

    /// 仓库的扫描结论（三态）。
    ///
    /// 把内部的三态原样暴露出去：消费方需要区分「确认为空」与「还没扫过」，
    /// 前者该点亮空仓库引导，后者两者都不该做（不能把「还不知道」
    /// 当成「确认非空」而让 idle 占位抢跑）。
    var repositoryScanState: AudioRepositoryScanState {
        switch repositoryIsKnownEmpty {
        case .some(true): return .empty
        case .some(false): return .nonEmpty
        case .none: return .unknown
        }
    }

    func totalCount() async -> Int {
        guard let repo = await repository else { return 0 }
        return await repo.getTotalCount()
    }

    func allURLs(reason: String) async -> [URL] {
        guard let repo = await repository else { return [] }
        return await repo.getAll(reason: reason)
    }

    func urls(offset: Int, limit: Int, reason: String) async -> [URL] {
        guard let repo = await repository else { return [] }
        return await repo.get(offset: offset, limit: limit, reason: reason)
    }

    func searchURLs(matching query: String, offset: Int, limit: Int, reason: String) async -> [URL] {
        guard let repo = await repository else { return [] }
        return await repo.searchURLs(matching: query, offset: offset, limit: limit, reason: reason)
    }

    func searchCount(matching query: String) async -> Int {
        guard let repo = await repository else { return 0 }
        return await repo.searchCount(matching: query)
    }

    func contains(_ url: URL) async -> Bool {
        guard let repo = await repository else { return false }
        return await repo.find(url) != nil
    }

    func delete(urls: [URL], verbose: Bool) async throws {
        try await delete(urls: urls, verbose: verbose, generation: storageGeneration)
    }

    /// 绑定到某个存储世代的删除：世代已失效说明存储位置已切换，这批 URL
    /// 属于上一任根，整批丢弃而不是落到新仓库上。
    func delete(urls: [URL], verbose: Bool, generation: AudioStorageGeneration) async throws {
        guard isCurrent(generation) else { return }
        guard let repo = await repository else {
            throw AudioPluginError.hostNotConfigured
        }
        guard isCurrent(generation) else { return }

        try await repo.deleteAudios(urls, verbose: verbose)
    }

    func sync(urls: [URL], verbose: Bool, isFirst: Bool) async {
        await sync(urls: urls, verbose: verbose, isFirst: isFirst, generation: storageGeneration)
    }

    /// 绑定到某个存储世代的同步：世代已失效说明存储位置已切换，这批快照
    /// 属于上一任根，整批丢弃——否则全量同步会用旧根的快照删掉新库的索引。
    func sync(urls: [URL], verbose: Bool, isFirst: Bool, generation: AudioStorageGeneration) async {
        guard isCurrent(generation) else { return }
        guard let repo = await repository else { return }
        guard isCurrent(generation) else { return }

        // 容量兜底：应用内写入走闸门，但仓库目录对用户可见——用户可以直接
        // 把文件拷进去。目录监控会把它们同步进来，这里挡住超限的那部分，
        // 只让它留在磁盘上而不进索引（额度放宽后，下一次同步自然回来）。
        //
        // 逐个读取文件身份（realpath 等）是同步文件系统调用，几千个文件
        // 放在主线程上会把 UI 卡死，因此筛选必须在通用执行器上完成。
        let admitted: [URL]
        if capacityPolicy.isEnforced, entitlement.isCapacityLimited, !urls.isEmpty {
            let fileLimit = capacityPolicy.fileLimit
            let admission = await Self.capacityAdmission(for: urls, repo: repo, fileLimit: fileLimit)
            guard isCurrent(generation) else { return }
            if admission.admitted.count < admission.candidateCount {
                Self.logger.warning(
                    "\(Self.t)⚠️ Sync capacity guard: admitted \(admission.admitted.count)/\(admission.candidateCount) file(s) (limit \(fileLimit ?? -1), existing \(admission.indexedCount))"
                )
                // 文件被留在磁盘上却进不了索引：必须告诉用户，否则「文件明明在
                // 却少了几首」看起来就是坏了。
                notify(.capacityLimited(
                    dropped: admission.candidateCount - admission.admitted.count,
                    limit: fileLimit ?? 0
                ))
            }
            admitted = admission.admitted
        } else {
            admitted = urls
        }
        guard isCurrent(generation) else { return }

        await repo.sync(admitted, verbose: verbose, isFirst: isFirst)
    }

    // MARK: - Entitlement changes

    /// 权益变化：只有「从受限变为不受限」需要动作。
    ///
    /// 免费额度挡下的文件仍留在磁盘上（见 `AudioSyncCapacityGuard`），
    /// 但没有任何东西会主动重新扫描——用户付了钱，库还是那 100 首。
    /// 这里在升级时刻立刻做一次全量同步，把被挡住的文件索引进库。
    private func handleEntitlementChange() {
        let limitedNow = entitlement.isCapacityLimited
        let wasLimited = wasCapacityLimited
        wasCapacityLimited = limitedNow
        guard wasLimited, !limitedNow else { return }
        Task { await self.rescanAfterCapacityRelaxed() }
    }

    private func rescanAfterCapacityRelaxed() async {
        guard let disk = audioDisk else { return }
        let generation = storageGeneration
        let urls: [URL]
        do {
            urls = try FileManager.default.contentsOfDirectory(
                at: disk,
                includingPropertiesForKeys: [.isRegularFileKey],
                options: [.skipsHiddenFiles]
            )
        } catch {
            Self.logger.error(
                "\(Self.t)⚠️ Capacity relaxed but listing \(disk.path) failed: \(error.localizedDescription)"
            )
            return
        }
        guard isCurrent(generation) else { return }
        await sync(urls: urls, verbose: false, isFirst: true, generation: generation)
    }

    /// 按容量上限筛选本次同步允许进入索引的文件（在通用执行器上运行）。
    ///
    /// 已经在索引里的文件永远放行：全量同步会删除「不在快照里」的每一行，
    /// 一旦把快照截断成前 N 个，存量记录就会连同排序与喜欢状态一起被删掉。
    private nonisolated static func capacityAdmission(
        for urls: [URL],
        repo: AudioRepo,
        fileLimit: Int?
    ) async -> CapacityAdmission {
        // 目录里还有文件夹与非音频文件：它们本来就会被 `AudioDB` 丢弃，
        // 不能先占掉额度。候选文件带着身份一起返回，下面直接复用。
        let candidates = AudioDB.uniqueSupportedAudioCandidates(urls)
        let indexed = await repo.getAll(reason: "capacity")
        let indexedIdentities = Set(indexed.map { AudioDB.canonicalAudioIdentity(for: $0) })
        let admitted = AudioSyncCapacityGuard.admittedURLs(
            candidates: candidates,
            indexedIdentities: indexedIdentities,
            existingCount: indexed.count,
            fileLimit: fileLimit
        )
        return CapacityAdmission(
            admitted: admitted,
            candidateCount: candidates.count,
            indexedCount: indexed.count
        )
    }

    func sort(url: URL?, reason: String) async {
        guard let repo = await repository else { return }
        await repo.sort(url, reason: reason)
    }

    func sortRandom(url: URL?, reason: String, verbose: Bool) async throws {
        guard let repo = await repository else {
            throw AudioPluginError.hostNotConfigured
        }
        try await repo.sortRandom(url, reason: reason, verbose: verbose)
    }

    @discardableResult
    func addObserver(
        _ callback: @escaping (AudioLibraryProvidingEvent) -> Void
    ) -> any AudioLibraryProvidingObserverHandle {
        let observer = AudioLibraryObserver(owner: self, callback: callback)
        observers.append(WeakAudioLibraryObserver(observer))
        if repositoryIsKnownEmpty == true {
            observer.invoke(.repositoryEmpty)
        }
        return observer
    }

    func invalidateRepository() {
        repositoryOpenTask?.task.cancel()
        repositoryOpenTask = nil
        cachedRepo = nil
        repositoryIsKnownEmpty = nil
        repositoryOpenErrorDescription = nil
        // 世代本身按存储根惰性推进；这里只是立刻丢弃缓存，让下一次读取
        // 重新解析到新根的仓库。
        _ = storageGeneration
        notify(.repositoryAvailabilityChanged)
    }

    func nextURL(after current: URL?, verbose: Bool) async throws -> URL? {
        guard let repo = await repository else { throw AudioPluginError.hostNotConfigured }
        return try await repo.getNextOf(current, verbose: verbose)
    }

    func previousURL(before current: URL?, verbose: Bool) async throws -> URL? {
        guard let repo = await repository else { throw AudioPluginError.hostNotConfigured }
        return try await repo.getPrevOf(current, verbose: verbose)
    }

    func firstURL() async throws -> URL? {
        guard let repo = await repository else { throw AudioPluginError.hostNotConfigured }
        return try await repo.getFirst()
    }

    func lastURL() async throws -> URL? {
        guard let repo = await repository else { throw AudioPluginError.hostNotConfigured }
        return try await repo.getLast()
    }

    /// 来自某个世代仓库的事件：世代已失效说明那座仓库属于上一任存储根，
    /// 它延迟到达的 `.synced(0)` 不允许把当前仓库的扫描结论改写成「空」。
    private func notify(_ event: AudioLibraryProvidingEvent, generation: AudioStorageGeneration) {
        guard isCurrent(generation) else { return }
        notify(event)
    }

    private func notify(_ event: AudioLibraryProvidingEvent) {
        let isEmpty: Bool?
        switch event {
        case .synced(let totalCount), .updated(let totalCount), .deleted(_, let totalCount):
            isEmpty = totalCount == 0
        case .syncing, .repositoryEmpty, .repositoryAvailabilityChanged, .sorting, .sortCompleted, .capacityLimited:
            isEmpty = nil
        }

        let shouldPublishEmpty = isEmpty == true && repositoryIsKnownEmpty != true
        if let isEmpty {
            repositoryIsKnownEmpty = isEmpty
        }

        observers.removeAll { $0.observer == nil }
        for observer in observers {
            observer.observer?.invoke(event)
        }

        if shouldPublishEmpty {
            observers.removeAll { $0.observer == nil }
            for observer in observers {
                observer.observer?.invoke(.repositoryEmpty)
            }
        }
    }
}

@MainActor
private final class AudioLibraryObserver: AudioLibraryProvidingObserverHandle {
    private weak var owner: AudioLibraryProvider?
    private let callback: (AudioLibraryProvidingEvent) -> Void
    private var cancelled = false

    init(owner: AudioLibraryProvider, callback: @escaping (AudioLibraryProvidingEvent) -> Void) {
        self.owner = owner
        self.callback = callback
    }

    func cancel() {
        guard !cancelled else { return }
        cancelled = true
        owner?.removeObserver(self)
    }

    func invoke(_ event: AudioLibraryProvidingEvent) {
        guard !cancelled else { return }
        callback(event)
    }
}

@MainActor
private final class WeakAudioLibraryObserver {
    weak var observer: AudioLibraryObserver?

    init(_ observer: AudioLibraryObserver) {
        self.observer = observer
    }
}

private extension AudioLibraryProvider {
    func removeObserver(_ observer: AudioLibraryObserver) {
        observers.removeAll { $0.observer === observer }
    }
}
