import Foundation
import ProviderAudioLibrary

/// 音频播放队列排序能力。
///
/// 收窄自内核 `AudioLibraryOrderingProviding`：播放模式切换到「顺序」或「随机」
/// 时，需要按新顺序重建播放队列。
///
/// 收窄的实际收益：入口原先用 `makeSortAction()` / `makeShuffleAction()` 两个
/// 闭包各自在内部 `resolveProvider(AudioLibraryOrderingProviding.self)`，解析与
/// 「Provider 未就绪则抛错」的降级语义重复两份；收敛到本能力后由 Adapter 统一承担。
@MainActor
protocol AudioQueueOrderingCapability: AnyObject {
    /// 按当前顺序重排播放队列；`currentURL` 用于保持当前曲目位置。
    func sort(currentURL: URL?) async throws

    /// 随机重排播放队列；`currentURL` 用于保持当前曲目位置。
    func shuffle(currentURL: URL?) async throws
}

/// 将内核 `AudioLibraryOrderingProviding` 收窄为播放队列排序能力。
///
/// 诊断字符串 `reason` 属于 Provider 的观测细节，由 Adapter 统一携带，
/// 调用方无需感知。
///
/// Provider 在**调用时**解析而不是装配时快照：本插件的 `onReady` 早于
/// 数据插件注册排序 Provider，快照会永久停在 nil（模式切换永远报错）；
/// 每次解析也能跟上插件禁用 / 重启后重新注册的实例。
@MainActor
final class AudioQueueOrderingCapabilityAdapter: AudioQueueOrderingCapability {
    private let resolveOrdering: @MainActor () -> (any AudioLibraryOrderingProviding)?

    init(resolveOrdering: @escaping @MainActor () -> (any AudioLibraryOrderingProviding)?) {
        self.resolveOrdering = resolveOrdering
    }

    func sort(currentURL: URL?) async throws {
        guard let ordering = resolveOrdering() else {
            throw AudioLibraryProvidingError.unavailable
        }
        await ordering.sort(url: currentURL, reason: "PlayModeChanged")
    }

    func shuffle(currentURL: URL?) async throws {
        guard let ordering = resolveOrdering() else {
            throw AudioLibraryProvidingError.unavailable
        }
        try await ordering.sortRandom(url: currentURL, reason: "PlayModeChanged", verbose: false)
    }
}