import Foundation
import KitEventObservation

@MainActor
public enum StorageProvidingEvent {
    case locationChanged(StorageLocation?)
    case storageAvailabilityChanged
}

@MainActor
public protocol StorageProvidingObserverHandle: AnyObject {
    func cancel()
}

/// 存储服务能力协议。
///
/// 统一管理应用的持久化存储位置（iCloud / 本地 / 自定义），吸收了旧版
/// `Config` 的存储位置逻辑，以及旧版音频、书籍、欢迎流程 Host 中的存储桥接面。
///
/// Kernel 只持有此协议，不依赖任何具体实现或旧版 Host。
///
/// ## 使用示例
///
/// ```swift
/// let root = kernel.resolveProvider((any StorageProviding).self)?.storageRoot
/// try let db = kernel.resolveProvider((any StorageProviding).self)?.databaseFile(name: "audio")
/// kernel.resolveProvider((any StorageProviding).self)?.setStorageLocation(.icloud)
/// ```
@MainActor
public protocol StorageProviding: AnyObject, ObservableObject {
    /// 当前存储位置；尚未配置时为 `nil`。
    var currentStorageLocation: StorageLocation? { get }

    /// 当前存储位置解析出的根 URL；不可用时为 `nil`。
    var storageRoot: URL? { get }

    /// 解析指定存储位置对应的根 URL；不可用时返回 `nil`。
    func storageRoot(for location: StorageLocation) -> URL?

    /// 是否已配置可用存储位置。
    var hasUsableStorageLocation: Bool { get }

    /// iCloud 是否可用（容器可解析且用户已登录）。
    var isICloudStorageAvailable: Bool { get }

    /// 数据库根目录（始终可用，按需创建）。
    var databaseRoot: URL { get }

    /// 在数据库根下创建（或获取）具名数据库文件 URL，按需创建父目录。
    ///
    /// - Parameter name: 数据库逻辑名（会生成 `<name>/<name>.db`）。
    /// - Returns: 数据库文件 URL。
    func databaseFile(name: String) throws -> URL

    /// 获取（或创建）指定插件的专属数据目录：`<databaseRoot>/<pluginID>/`。
    ///
    /// 每个插件用它保存自己的持久化数据（对齐 Lumi `StorageProviding.pluginDataDirectory(for:)`）。
    ///
    /// 注意：本方法**会创建目录**。若调用方需要先判断该目录是否已存在
    /// （例如目录迁移），请改用 `pluginDataDirectoryPath(for:)`——它只解析
    /// 路径，不产生任何副作用。
    ///
    /// - Parameter pluginID: 插件 ID。
    /// - Returns: 插件数据目录 URL。
    func pluginDataDirectory(for pluginID: String) -> URL

    /// 解析指定插件的专属数据目录路径：`<databaseRoot>/<pluginID>/`。
    ///
    /// 与 `pluginDataDirectory(for:)` 的区别是**不创建目录**。
    /// 需要「先判断存在性、再决定是否创建」的调用方必须用它，否则目录会被
    /// 提前创建出来，让基于存在性的判断永远失效。
    ///
    /// - Parameter pluginID: 插件 ID。
    /// - Returns: 插件数据目录 URL（目录可能尚不存在）。
    func pluginDataDirectoryPath(for pluginID: String) -> URL

    /// 设置存储位置并持久化，同时广播变更事件。
    func setStorageLocation(_ location: StorageLocation?)

    /// 清除存储位置配置并广播重置事件。
    func resetStorageLocation()

    /// 持久化存储位置并广播变更事件；写入失败时抛出，且**不**广播任何事件。
    ///
    /// 迁移提交与重置这类「失败必须让 UI 知道」的动作走这里；`setStorageLocation`
    /// 只用于可以容忍静默失败的调用方。
    func persistStorageLocation(_ location: StorageLocation?) throws

    @discardableResult
    func addObserver(_ callback: @escaping (StorageProvidingEvent) -> Void) -> any StorageProvidingObserverHandle
}

public extension StorageProviding {
    @discardableResult
    func addObserver(_ callback: @escaping (StorageProvidingEvent) -> Void) -> any StorageProvidingObserverHandle {
        NoopStorageProvidingObserverHandle()
    }

    /// 默认实现：把失败传播能力视为「不存在」，退化为普通写入。
    ///
    /// 只有真正落盘的实现才需要覆写它；替身与无持久化的实现保持既有语义。
    func persistStorageLocation(_ location: StorageLocation?) throws {
        setStorageLocation(location)
    }

    /// 默认实现：直接在数据根下拼接插件 ID，不创建目录。
    ///
    /// 目录的创建留给 `pluginDataDirectory(for:)`，保持「解析路径」与
    /// 「创建目录」两件事分离。
    func pluginDataDirectoryPath(for pluginID: String) -> URL {
        databaseRoot.appendingPathComponent(pluginID, isDirectory: true)
    }
}

@MainActor
public final class NoopStorageProvidingObserverHandle: StorageProvidingObserverHandle {
    public init() {}
    public func cancel() {}
}

extension EventObserverHandle: StorageProvidingObserverHandle {}
