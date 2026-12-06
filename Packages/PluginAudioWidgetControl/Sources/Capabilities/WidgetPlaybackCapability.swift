import Foundation
import ProviderPlayback

/// Widget 播放事件：Widget 既发命令（Darwin 通知），也把当前播放状态
/// 展示在主屏小组件上，因此需要订阅状态与曲目变化。
@MainActor
enum WidgetPlaybackEvent {
    /// 播放状态变化。
    case stateChanged(PlaybackStatus)
    /// 当前播放文件变化。
    case assetChanged(url: URL?)
}

/// Widget 播放监听句柄。
@MainActor
protocol WidgetPlaybackObserverHandle: AnyObject {
    /// 停止接收后续播放事件。重复调用无副作用。
    func cancel()
}

/// Widget 控制与数据同步所需的最小播放能力。
@MainActor
protocol WidgetPlaybackCapability: AnyObject {
    /// 当前播放文件；无播放时为 `nil`。
    var currentURL: URL? { get }

    /// 当前播放状态。
    var state: PlaybackStatus { get }

    /// 当前播放模式（用于「单曲/列表循环」的边界回绕判断）。
    var playMode: PlaybackMode { get }

    /// 播放指定文件。
    func play(_ url: URL) async

    /// 暂停播放。
    func pause()

    /// 播放/暂停切换。
    func toggle()

    /// 订阅播放状态与曲目变化；返回句柄需自行 `cancel()`。
    @discardableResult
    func addObserver(
        _ callback: @escaping (WidgetPlaybackEvent) -> Void
    ) -> any WidgetPlaybackObserverHandle
}

/// 将内核 `PlaybackProviding` 收窄为 Widget 控制的播放能力。
@MainActor
final class WidgetPlaybackCapabilityAdapter: WidgetPlaybackCapability {
    /// 持有内核 Provider 用 `weak`：Provider 可能已被 unregister，
    /// 此时能力退化为「无播放」而非延长其生命周期。
    private weak var playback: (any PlaybackProviding)?

    init(playback: (any PlaybackProviding)?) {
        self.playback = playback
    }

    var currentURL: URL? { playback?.currentURL }
    var state: PlaybackStatus { playback?.state ?? .idle }
    var playMode: PlaybackMode { playback?.playMode ?? .sequence }

    func play(_ url: URL) async {
        await playback?.play(url)
    }

    func pause() {
        playback?.pause()
    }

    func toggle() {
        playback?.toggle()
    }

    @discardableResult
    func addObserver(
        _ callback: @escaping (WidgetPlaybackEvent) -> Void
    ) -> any WidgetPlaybackObserverHandle {
        guard let playback else { return WidgetPlaybackObserverHandleBox(cancelAction: nil) }
        let handle = playback.addObserver { event in
            switch event {
            case .stateChanged(let state):
                callback(.stateChanged(state))
            case .assetChanged(let url):
                callback(.assetChanged(url: url))
            default:
                break
            }
        }
        return WidgetPlaybackObserverHandleBox(cancelAction: handle.cancel)
    }
}

/// 将内核的 `PlaybackProvidingObserverHandle` 适配为本插件的句柄类型，
/// 避免 Provider 的句柄类型泄漏到能力协议之外。
@MainActor
private final class WidgetPlaybackObserverHandleBox: WidgetPlaybackObserverHandle {
    private var cancelAction: (() -> Void)?

    init(cancelAction: (() -> Void)?) {
        self.cancelAction = cancelAction
    }

    func cancel() {
        cancelAction?()
        cancelAction = nil
    }
}
