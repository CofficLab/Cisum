import Foundation
import KitEventObservation

public enum AudioLibraryProvidingError: Error, Sendable {
    case unavailable
}

/// 音频库发生变化时对外发布的领域事件。
///
/// 事件只描述跨插件可观察的事实，不暴露 SwiftData、NotificationCenter
/// 或任何具体仓库类型。
public enum AudioLibraryProvidingEvent: Sendable {
    case syncing
    case synced(totalCount: Int)
    case updated(totalCount: Int)
    case deleted(urls: [URL], totalCount: Int)
    /// The repository has been successfully scanned or changed and contains no indexed audio.
    case repositoryEmpty
    /// The backing storage location changed and callers should re-check availability.
    case repositoryAvailabilityChanged
    case sorting
    case sortCompleted
    /// 目录同步时被免费额度挡下的文件数：文件仍在磁盘上，但没有进入索引。
    case capacityLimited(dropped: Int, limit: Int)
}

@MainActor
public protocol AudioLibraryProvidingObserverHandle: AnyObject {
    func cancel()
}

/// 音乐仓库的**扫描结论**（三态）。
///
/// 仓库「有没有歌」这个问题，在扫描完成前是**答不了的**：
/// 还没扫过时数据库里同样没有记录，那不是「仓库是空的」的证据。
/// 把三态显式建模，消费方就不必各自重新解释一遍计数。
public enum AudioRepositoryScanState: Sendable, Equatable {
    /// 还没扫过——不知道。
    case unknown
    /// 扫完了，确认为空。
    case empty
    /// 扫完了，确认非空。
    case nonEmpty
}

/// 音频库能力协议。
///
/// Kernel 只定义 AudioDB 所需的抽象能力，不依赖 `AudioRepo` 或任何具体
/// 音频插件模块。具体的音频插件可以在 `onBoot` 阶段注册实现。
@MainActor
public protocol AudioLibraryProviding: AnyObject, Sendable {
    /// 当前音频文件所在的目录。
    var audioDisk: URL? { get }

    /// 当前实现支持导入的文件扩展名。
    var supportedExtensions: [String] { get }

    /// 音频库是否已准备好访问。
    var isAvailable: Bool { get }

    /// 当前存储根的世代令牌；存储位置每变化一次就推进一次。
    ///
    /// 跨越异步挂起的写入 / 发布路径必须在动手前复核自己捕获的世代：
    /// 上一任存储根的扫描快照、导入结果一旦落到新根上，就会覆盖新库的索引、
    /// 把文件拷进新目录，或把新库的扫描状态改写成旧库的结论。
    var storageGeneration: AudioStorageGeneration { get }

    /// 音乐仓库是否确认为空。
    ///
    /// 只有在**完成过一次扫描**之后才有结论：还没扫过的仓库同样「数不出文件」，
    /// 那是「还不知道」，不是「是空的」。数据层因此区分三态——未知 / 空 / 非空，
    /// 消费方（如空仓库引导、「更多」按钮的提示）直接读这个结论，不必各自
    /// 重新解释一遍计数。
    var isRepositoryEmpty: Bool { get }

    /// 音乐仓库的**扫描结论**（三态）。
    ///
    /// `isRepositoryEmpty` 是二值的：`false` 同时涵盖「确认为空」与
    /// 「还没扫过」两种截然不同的状态。需要区分这三态的消费方
    /// （如播放器的 idle 占位：只有「确认非空」才说明「仓库里有歌但用户还没选」）
    /// 读这个属性。
    var repositoryScanState: AudioRepositoryScanState { get }

    /// 数据库容器打开失败的原因；`nil` 表示容器可以打开，或尚未尝试。
    ///
    /// 容器打不开时仓库读取会退回空结果，但那不是「仓库是空的」——
    /// 消费方据此展示「资料库无法打开」，而不是空库引导。
    var repositoryOpenErrorDescription: String? { get }

    /// 当前音频库中的项目数量。
    func totalCount() async -> Int

    /// 按稳定播放顺序读取音频 URL。
    func allURLs(reason: String) async -> [URL]

    /// 分页读取音频 URL。
    func urls(offset: Int, limit: Int, reason: String) async -> [URL]

    /// 按标题搜索音频（大小写与变音符号不敏感），按播放顺序分页返回。
    ///
    /// 空查询没有意义：调用方应改走 `urls(offset:limit:reason:)`。
    func searchURLs(matching query: String, offset: Int, limit: Int, reason: String) async -> [URL]

    /// 匹配搜索条件的音频数量。
    func searchCount(matching query: String) async -> Int

    /// 判断 URL 是否存在于音频库中。
    func contains(_ url: URL) async -> Bool

    /// 删除音频文件及其索引记录。
    func delete(urls: [URL], verbose: Bool) async throws

    /// 将文件系统扫描结果同步到音频库。
    func sync(urls: [URL], verbose: Bool, isFirst: Bool) async

    /// 调整播放顺序。
    func sort(url: URL?, reason: String) async

    /// 随机调整播放顺序。
    func sortRandom(url: URL?, reason: String, verbose: Bool) async throws

    /// Observers receive future library events. If the provider has already
    /// confirmed an empty repository, the empty event is replayed immediately.
    @discardableResult
    func addObserver(_ callback: @escaping (AudioLibraryProvidingEvent) -> Void) -> any AudioLibraryProvidingObserverHandle
}

public extension AudioLibraryProviding {
    /// 不跟踪存储世代的实现方（测试替身）落到一个恒定令牌：世代永不推进，
    /// 因此绑定到它的操作不会被判为过期。
    var storageGeneration: AudioStorageGeneration { AudioStorageGeneration(rawValue: 0) }

    /// 默认不认为仓库为空：不知道 ≠ 是空的。
    ///
    /// 不跟踪扫描状态的实现方（如测试替身）会落到这个默认值——引导不出现，
    /// 而不是误报「仓库是空的」。
    var isRepositoryEmpty: Bool { false }

    /// 默认**不知道**扫描结论。
    ///
    /// 不跟踪扫描状态的实现方拿不出「确认非空」这个结论，
    /// 于是依赖它的 UI 不会抢跑（播放器的 idle 占位要等明确的非空信号）。
    var repositoryScanState: AudioRepositoryScanState { .unknown }

    /// 默认不报告容器打开失败：不知道 ≠ 打不开。
    var repositoryOpenErrorDescription: String? { nil }

    /// 默认不支持搜索：返回空结果而不是未过滤的整库。
    ///
    /// 把「不支持」伪装成「全都匹配」会让搜索框看起来能用，却把所有
    /// 结果原样列出来——那是比没有搜索更糟的误导。
    func searchURLs(matching query: String, offset: Int, limit: Int, reason: String) async -> [URL] { [] }

    func searchCount(matching query: String) async -> Int { 0 }

    @discardableResult
    func addObserver(_ callback: @escaping (AudioLibraryProvidingEvent) -> Void) -> any AudioLibraryProvidingObserverHandle {
        NoopAudioLibraryProvidingObserverHandle()
    }
}

@MainActor
public final class NoopAudioLibraryProvidingObserverHandle: AudioLibraryProvidingObserverHandle {
    public init() {}
    public func cancel() {}
}

extension EventObserverHandle: AudioLibraryProvidingObserverHandle {}
