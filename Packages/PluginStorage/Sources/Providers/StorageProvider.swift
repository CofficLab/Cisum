import CisumProviderStorage
import KernelCore
import ProviderPlugin
import Foundation
import KitEventObservation
import MagicKit
import OSLog
import ProviderStorage

private typealias CisumStorageProvidingEvent = CisumProviderStorage.StorageProvidingEvent

/// 存储位置配置的解析结果：当前配置及其对应的根目录。
private struct ResolvedStorage: Equatable {
    let location: StorageLocation?
    let root: URL?
}

/// `StorageProviding` 的具体实现。
///
/// 目录结构（对齐 Lumi/GitOK `DefaultStorageProvider`）：
/// - 数据根目录：`~/Library/Application Support/<bundleID>/db_<debug|production>_v<majorVersion>/`
/// - 插件数据目录：`<root>/<pluginID>/`（无 `Plugins/` 中间层）
/// - 数据库文件：`<root>/<name>/<name>.db`
///
/// 吸收了旧版 `Config` 的存储位置逻辑（iCloud / 本地 / 自定义）与数据库目录
/// 管理，成为存储能力的唯一数据源。
///
/// 存储位置配置本身**不**存在 `UserDefaults` 里，而是写进本插件自己的
/// 数据目录（`<root>/<pluginID>/storage-location.json`），详见
/// `StorageLocationStore`。存储变更通过 `StorageProvidingEvent` 广播。
@MainActor
public final class StorageProvider: ObservableObject, CisumProviderStorage.StorageProviding, ProviderStorage.StorageProviding {
    /// 存储位置配置的磁盘存储。
    ///
    /// 配置写进本插件自己的数据目录（`<databaseRoot>/<pluginID>/storage-location.json`），
    /// 不再用 `UserDefaults`——偏好域会被 iCloud 同步，而「数据放在哪」是
    /// 设备本地的决策。详见 `StorageLocationStore`。
    private let locationStore: StorageLocationStore

    /// 数据根目录名：`db_<debug|production>_v<majorVersion>`（对齐 Lumi/GitOK 命名规则）。
    private let dataRootDirectoryName: String

    /// 缓存的数据库根目录（init 时尽力创建）。
    public let databaseRoot: URL
    private let eventObservers = EventObserverStore<CisumStorageProvidingEvent>()

    /// 运行时 iCloud 身份 / 账号变化观察者。
    private var identityObserver: UbiquityIdentityObserver?

    /// 存储位置与根目录的解析缓存。
    ///
    /// `storageRoot` 会被世代复核、目录监控每次回调高频读取；每次重读
    /// `storage-location.json` 并解析 iCloud 容器路径是多余的主线程 I/O。
    /// 配置只经本 Provider 的 persist / reset 改写，iCloud 身份变化由观察者
    /// 广播，因此这两处即可准确失效缓存。
    private var cachedStorage: ResolvedStorage?

    /// - Parameters:
    ///   - databaseRoot: 数据根目录。缺省按标准规则解析。
    ///   - pluginID: 本插件 id，决定配置文件的落盘目录。
    ///   - migratesLegacyRoots: 是否把历史数据根合并进当前根。生产启动必须
    ///     开启；只想验证存储契约的测试可关闭，避免触碰真实应用目录。
    public init(
        databaseRoot: URL? = nil,
        pluginID: String = StoragePlugin.pluginID,
        migratesLegacyRoots: Bool = true
    ) {
        dataRootDirectoryName = DataRootDirectoryNaming.directoryName()
        let root = databaseRoot
            ?? MagicApp.getAppSpecificSupportDirectory()
                .appendingPathComponent(dataRootDirectoryName, isDirectory: true)
        if migratesLegacyRoots {
            // 先合并更早的数据根（无版本号的 3.x 根、更老版本号的根），
            // 再让任何插件看到当前根：否则升级后曲库/书籍/iCloud 选择都「消失」。
            DataRootMigration.migrateLegacyRoots(into: root)
        } else {
            try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        }
        self.databaseRoot = root
        locationStore = StorageLocationStore(databaseRoot: root, pluginID: pluginID)

        let observer = UbiquityIdentityObserver { [weak self] in
            MainActor.assumeIsolated { self?.handleUbiquityIdentityChange() }
        }
        observer.start()
        identityObserver = observer
    }

    deinit {
        identityObserver?.stop()
    }

    // MARK: - Lumi ProviderStorage compatibility

    /// Lumi's shared storage contract uses the same application data root as
    /// Cisum's database root. Keeping this as a computed property ensures both
    /// protocol views always refer to the same directory.
    public var dataRootDirectory: URL { databaseRoot }

    /// Shared Lumi plugins keep infrastructure data under the same Core
    /// directory used by Cisum's storage root.
    public func coreDataDirectory() -> URL {
        let directory = databaseRoot.appendingPathComponent("Core", isDirectory: true)
        try? Self.ensureDirectory(at: directory)
        return directory
    }

    public var currentStorageLocation: StorageLocation? {
        resolvedStorage().location
    }

    public var storageRoot: URL? {
        resolvedStorage().root
    }

    private func resolvedStorage() -> ResolvedStorage {
        if let cachedStorage { return cachedStorage }
        let location = locationStore.load()
        let root = location.flatMap { storageRoot(for: $0) }
        let resolved = ResolvedStorage(location: root == nil ? nil : location, root: root)
        cachedStorage = resolved
        return resolved
    }

    public func storageRoot(for location: StorageLocation) -> URL? {
        switch location {
        case .icloud: MagicApp.getCloudDocumentsDirectory()
        case .local: MagicApp.getDocumentsDirectory()
        case .custom: nil
        }
    }

    public var hasUsableStorageLocation: Bool { resolvedStorage().location != nil }

    public var isICloudStorageAvailable: Bool { storageRoot(for: .icloud) != nil }

    public func databaseFile(name: String) throws -> URL {
        let dir = databaseRoot.appendingPathComponent(name, isDirectory: true)
        try Self.ensureDirectory(at: dir)
        return dir.appendingPathComponent("\(name).db")
    }

    public func pluginDataDirectory(for pluginID: String) -> URL {
        let dir = pluginDataDirectoryPath(for: pluginID)
        try? Self.ensureDirectory(at: dir)
        return dir
    }

    /// 解析插件数据目录路径，**不创建目录**。
    ///
    /// 与 `pluginDataDirectory(for:)` 分开，是为了让目录迁移能在目录被
    /// 创建之前判断「新目录是否已存在」——若先创建再判断，迁移永远不会执行。
    public func pluginDataDirectoryPath(for pluginID: String) -> URL {
        databaseRoot.appendingPathComponent(pluginID, isDirectory: true)
    }

    public func setStorageLocation(_ location: StorageLocation?) {
        do {
            try persistStorageLocation(location)
        } catch {
            os_log(.error, "Persisting storage location failed: \(error.localizedDescription)")
        }
    }

    public func resetStorageLocation() {
        do {
            try persistStorageLocation(nil)
        } catch {
            os_log(.error, "Resetting storage location failed: \(error.localizedDescription)")
        }
    }

    /// 持久化存储位置并广播变更事件。
    ///
    /// 事件只在配置**真的落盘之后**广播：写入失败时抛出，且一个事件都不发——
    /// 否则迁移会把「没保存成功」报成完成，重置会把旧配置当成已清除。
    public func persistStorageLocation(_ location: StorageLocation?) throws {
        try locationStore.save(location)
        cachedStorage = nil
        eventObservers.send(.locationChanged(location))
        eventObservers.send(.storageAvailabilityChanged)
    }

    /// iCloud 身份 / 账号变化后广播可用性事件，让所有消费方重新解析存储。
    private func handleUbiquityIdentityChange() {
        cachedStorage = nil
        URL.invalidateCloudContainerCache()
        eventObservers.send(.storageAvailabilityChanged)
    }

    @discardableResult
    public func addObserver(
        _ callback: @escaping (CisumProviderStorage.StorageProvidingEvent) -> Void
    ) -> any CisumProviderStorage.StorageProvidingObserverHandle {
        eventObservers.add(callback)
    }

    // MARK: - 数据根目录命名（对齐 GitOK DefaultStorageProvider）

    /// 数据根目录名：`db_<debug|production>_v<majorVersion>`。
    ///
    /// 转发到 `DataRootDirectoryNaming`——命名规则只有一份定义，
    /// 其它插件与调试入口一律复用它，避免各处抄一份后改版本号策略时漏改。
    static func dataRootDirectoryName(debug: Bool, majorVersion: Int) -> String {
        DataRootDirectoryNaming.directoryName(isDebug: debug, majorVersion: majorVersion)
    }

    /// 解析主版本号：`"5.3.1" -> 5`；无法解析时回退 1。
    static func majorVersion(from versionString: String) -> Int {
        DataRootDirectoryNaming.majorVersion(from: versionString)
    }

    private static func ensureDirectory(at url: URL) throws {
        var isDirectory: ObjCBool = false
        if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory), !isDirectory.boolValue {
            try FileManager.default.removeItem(at: url)
        } else if (try? FileManager.default.destinationOfSymbolicLink(atPath: url.path)) != nil {
            try FileManager.default.removeItem(at: url)
        }
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }
}
