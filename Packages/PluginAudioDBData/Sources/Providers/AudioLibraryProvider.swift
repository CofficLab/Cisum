import ProviderAudioLibrary
import CisumProviderStorage
import Foundation
import MagicKit
import OSLog
import SwiftData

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
            if let cachedRepo {
                return cachedRepo
            }
            let pluginID = "com.coffic.cisum.plugin.audio-db-data"
            // 迁移旧目录（audio → AudioDBDataPlugin → 当前 id）。
            // 必须在目标目录被创建之前迁移，否则迁移永远不执行。
            // 迁移只依赖 databaseRoot，不能放在 storageRoot 的 guard 之后：
            // 升级后首次启动存储位置尚未确定时也会走到这里。
            migrateLegacyDirectoryIfNeeded(pluginID: pluginID)
            guard let disk = audioDisk else { return nil }
            let pluginDir = storage.pluginDataDirectory(for: pluginID)
            let databaseURL = pluginDir.appendingPathComponent("audio.db", isDirectory: false)
            let container: ModelContainer
            do {
                container = try AudioConfigRepo.getContainer(databaseURL: databaseURL)
            } catch {
                os_log(
                    .error,
                    "💾 音频数据库打开失败 \(databaseURL.path): \(error.localizedDescription)"
                )
                repositoryOpenErrorDescription = error.localizedDescription
                return nil
            }
            repositoryOpenErrorDescription = nil
            // 事件必须带着创建它的那一代仓库身份回来：旧仓库的延迟事件
            // 不允许改写新根的扫描结论。
            let generation = storageGeneration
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
        }
    }

    /// 迁移历史目录到当前插件目录（如果需要）。
    ///
    /// 目录名随插件 id 变过两轮（`audio` → `AudioDBDataPlugin` → 反向 DNS），
    /// 历史目录名由存储层统一登记，这里只负责调用。
    private func migrateLegacyDirectoryIfNeeded(pluginID: String) {
        PluginDataDirectoryMigration.migrate(
            legacyDirectoryNames: PluginDataDirectoryHistory.legacyDirectoryNames(for: pluginID),
            pluginID: pluginID,
            dataRootDirectory: storage.databaseRoot
        )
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
        let admitted = await capacityAdmittedURLs(urls, repo: repo)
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

    /// 按容量上限筛选本次同步允许进入索引的文件。
    ///
    /// 已经在索引里的文件永远放行：全量同步会删除「不在快照里」的每一行，
    /// 一旦把快照截断成前 N 个，存量记录就会连同排序与喜欢状态一起被删掉。
    private func capacityAdmittedURLs(_ urls: [URL], repo: AudioRepo) async -> [URL] {
        guard !urls.isEmpty else { return urls }
        guard capacityPolicy.isEnforced, entitlement.isCapacityLimited else { return urls }

        // 目录里还有文件夹与非音频文件：它们本来就会被 `AudioDB` 丢弃，
        // 不能先占掉额度。
        let candidates = AudioDB.uniqueSupportedAudioFiles(urls)
        let indexed = await repo.getAll(reason: "capacity")
        let indexedIdentities = Set(indexed.map { AudioDB.canonicalAudioIdentity(for: $0) })
        let fileLimit = capacityPolicy.fileLimit

        let admitted = AudioSyncCapacityGuard.admittedURLs(
            urls: candidates,
            indexedIdentities: indexedIdentities,
            existingCount: indexed.count,
            fileLimit: fileLimit
        )
        if admitted.count < candidates.count {
            Self.logger.warning(
                "\(Self.t)⚠️ Sync capacity guard: admitted \(admitted.count)/\(candidates.count) file(s) (limit \(fileLimit ?? -1), existing \(indexed.count))"
            )
            // 文件被留在磁盘上却进不了索引：必须告诉用户，否则「文件明明在
            // 却少了几首」看起来就是坏了。
            notify(.capacityLimited(dropped: candidates.count - admitted.count, limit: fileLimit ?? 0))
        }
        return admitted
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
