import Foundation
import ProviderBook

/// 本插件关心的书籍库事件。
@MainActor
enum BookStatusLibraryEvent {
    case librarySyncing
    case librarySynced
    case librarySyncFailed
    case libraryChanged
    case libraryDeleted
    case playbackStateChanged(url: URL?)
}

/// 书库事件监听句柄。
@MainActor
protocol BookStatusLibraryObserverHandle: AnyObject {
    func cancel()
}

/// 载入横幅与继续收听卡所需的最小书籍库能力。
@MainActor
protocol BookLoadingLibraryCapability: AnyObject {
    /// 书库磁盘根目录；用于识别「单文件书」而不是一个章节。
    var libraryDisk: URL? { get }
    /// 有声书支持的扩展名；章节位置统计与书卡口径保持一致。
    var playableExtensions: Set<String> { get }
    /// 顶层书籍条目；不可用时返回空数组。
    func books() async -> [BookDTO]
    /// 书籍封面原始数据。
    func coverData(for bookURL: URL) async -> Data?
    /// 指定书籍的播放状态。
    func playbackState(for bookURL: URL) async -> BookPlaybackStateDTO?
    /// 跨设备同步的当前书籍 URL 偏好。
    func currentBookURL() -> URL?
    /// 跨设备同步的当前书籍播放进度偏好。
    func currentBookTime() -> TimeInterval?

    @discardableResult
    func addObserver(
        _ callback: @escaping (BookStatusLibraryEvent) -> Void
    ) -> any BookStatusLibraryObserverHandle
}

/// 把内核 `BookDatabaseProviding` 收窄为本插件需要的能力。
///
/// 持有惰性解析闭包而不是 Provider 快照：数据层插件的 boot 顺序不固定，
/// 快照会让能力在 Provider 稍后就绪时永久失效。
@MainActor
final class BookLoadingLibraryCapabilityAdapter: BookLoadingLibraryCapability {
    private let resolve: @MainActor @Sendable () -> (any BookDatabaseProviding)?

    init(resolve: @escaping @MainActor @Sendable () -> (any BookDatabaseProviding)?) {
        self.resolve = resolve
    }

    var libraryDisk: URL? {
        resolve()?.bookDisk
    }

    var playableExtensions: Set<String> {
        Set(BookPluginInfo.supportedExtensions)
    }

    func books() async -> [BookDTO] {
        guard let provider = resolve() else { return [] }
        return await provider.books(reason: "BookStatus")
    }

    func coverData(for bookURL: URL) async -> Data? {
        await resolve()?.coverData(for: bookURL)
    }

    func playbackState(for bookURL: URL) async -> BookPlaybackStateDTO? {
        await resolve()?.playbackState(for: bookURL)
    }

    func currentBookURL() -> URL? {
        resolve()?.currentBookURL()
    }

    func currentBookTime() -> TimeInterval? {
        resolve()?.currentBookTime()
    }

    @discardableResult
    func addObserver(
        _ callback: @escaping (BookStatusLibraryEvent) -> Void
    ) -> any BookStatusLibraryObserverHandle {
        guard let provider = resolve() else {
            return BookStatusLibraryHandleBox(cancelAction: nil)
        }
        let handle = provider.addObserver { event in
            switch event {
            case .librarySyncing: callback(.librarySyncing)
            case .librarySynced: callback(.librarySynced)
            case .librarySyncFailed: callback(.librarySyncFailed)
            case .libraryChanged: callback(.libraryChanged)
            case .libraryDeleted: callback(.libraryDeleted)
            case .playbackStateChanged(let url): callback(.playbackStateChanged(url: url))
            case .storageLocationChanged: break
            }
        }
        return BookStatusLibraryHandleBox(cancelAction: handle.cancel)
    }
}

@MainActor
private final class BookStatusLibraryHandleBox: BookStatusLibraryObserverHandle {
    private var cancelAction: (() -> Void)?

    init(cancelAction: (() -> Void)?) {
        self.cancelAction = cancelAction
    }

    func cancel() {
        cancelAction?()
        cancelAction = nil
    }
}
