import Combine
import Foundation
import MagicKit
import os
import ProviderPlayback
import ProviderScene

/// 播放控制按钮的状态容器。
///
/// 外部播放和场景事件由 Observer 回写；曲目导航由 Provider 提供。
/// ViewModel 不持有 Kernel。
@MainActor
final class ControlButtonsViewModel: ObservableObject, SuperLog {
    nonisolated static let verbose = true
    private static let log = Logger(subsystem: "com.yueyi.cisum", category: "ControlButtons")

    @Published private(set) var isPlaying = false
    /// 下载/加载等待期间为 true：播放按钮据此禁用，
    /// 避免用户点击后被状态机静默忽略（点了没任何反应）。
    @Published private(set) var isBusy = false
    @Published private(set) var playMode: PlaybackMode = .sequence
    /// 音乐仓库是否为空：为空时「⋯」按钮给出引导，提示用户去仓库添加音乐。
    @Published private(set) var isRepositoryEmpty = false
    /// 内容区（音乐仓库）当前是否可见：可见时不再显示引导——用户已经能看到
    /// 仓库自己的空态页面。
    @Published private(set) var isContentViewVisible = false
    /// 播放、导航与提示能力（Capabilities 目录收窄），`weak` 持有。
    private weak var playback: (any PlaybackControlCapability)?
    private weak var navigation: (any TrackNavigationCapability)?
    private weak var toast: (any PlaybackControlToastCapability)?
    private let targetScene: AppScene
    private var currentScene: AppScene?
    private var controlGeneration = 0
    /// 最近一次已提示过的失败，用于去重，避免状态抖动反复弹窗。
    private var lastPresentedFailure: PlaybackFailure?
    /// 本 VM 所在窗口标识，错误面板据此只在来源窗口显示。
    private var sourceWindowID: String?

    /// 由视图层根据窗口环境更新来源窗口标识。
    func setSourceWindowID(_ windowID: String?) {
        sourceWindowID = windowID
    }

    init(
        playback: (any PlaybackControlCapability)?,
        navigation: (any TrackNavigationCapability)? = nil,
        toast: (any PlaybackControlToastCapability)? = nil,
        targetScene: AppScene = .music,
        currentScene: AppScene? = nil
    ) {
        self.playback = playback
        self.navigation = navigation
        self.toast = toast
        self.targetScene = targetScene
        self.currentScene = currentScene
        if let playback {
            isPlaying = playback.isPlaying
            playMode = playback.playMode
        }
    }

    var shouldActivateControl: Bool {
        currentScene == targetScene
    }

    /// 是否应该展示空仓库引导：当前是该按钮组的场景、仓库为空，且仓库视图
    /// 还没有展开。
    ///
    /// 场景未恢复（`nil`）时按本组场景处理：这与首启时按音乐场景点亮引导的
    /// 约定一致。切到有声书等其它场景后，音乐仓库的提示气泡不应继续出现。
    var shouldShowRepositoryGuidance: Bool {
        isRepositoryEmpty && !isContentViewVisible && isTargetSceneActive
    }

    /// 当前是否仍处于本按钮组所属的场景。
    private var isTargetSceneActive: Bool {
        currentScene == nil || currentScene == targetScene
    }

    /// 接收仓库空/非空结论。
    func applyRepositoryState(_ event: RepositoryStateEvent) {
        switch event {
        case .empty:
            isRepositoryEmpty = true
        case .filled:
            isRepositoryEmpty = false
        }
    }

    /// 接收内容区显隐变化。
    func applyContentVisibility(_ visible: Bool) {
        isContentViewVisible = visible
    }

    func applyStateChanged(_ state: PlaybackStatus) {
        isPlaying = state == .playing
        isBusy = state.isLoading

        guard case .failed(let failure) = state else {
            lastPresentedFailure = nil
            return
        }

        // 本按钮组所属场景（音乐）的失败由封面区的错误条就地展示，
        // 提供原因与重试入口。这里绝不能再弹模态：Toast 的模态遮罩会
        // 挡住整个播放器并吞掉点击，用户感受到的就是「App 卡死」。
        if isTargetSceneActive {
            lastPresentedFailure = nil
            Self.log.error("\(Self.t)❌ Playback failed (shown in Hero): \(Self.failureDescription(failure))")
            return
        }

        // 有声书的 iCloud 载入失败由载入横幅负责取消/重试；这里再弹模态
        // 提示只会遮住横幅自己的恢复入口。其它场景外的失败仍然提示，
        // 避免有声书里的非 iCloud 失败变成静默失败。
        if case .iCloudDownloadFailed = failure {
            lastPresentedFailure = nil
            return
        }

        // 失败必须让用户看得见：之前 .failed 只折算成 isPlaying = false，
        // 表现为「点了播放没反应，也没有任何提示」。
        guard failure != lastPresentedFailure else { return }
        lastPresentedFailure = failure

        let message = Self.failureDescription(failure)
        Self.log.error("\(Self.t)❌ Playback failed: \(message)")
        presentError(
            title: String(localized: "Cannot play audio", bundle: .module),
            message: message
        )
    }

    private static func failureDescription(_ failure: PlaybackFailure) -> String {
        switch failure {
        case .noAsset:
            return String(localized: "The playback service is unavailable.", bundle: .module)
        case .invalidAsset:
            return String(localized: "The audio file is unavailable or not downloaded.", bundle: .module)
        case .networkError(let message), .playbackError(let message):
            return message
        case .unsupportedFormat(let ext):
            return String(localized: "Unsupported audio format", bundle: .module) + ": " + ext
        case .invalidURL(let scheme):
            return String(localized: "Invalid audio URL", bundle: .module) + ": " + scheme
        case .iCloudDownloadFailed:
            return String(localized: "The audio file could not be downloaded from iCloud", bundle: .module)
        }
    }

    func applyPlayModeChanged(_ mode: PlaybackMode) {
        playMode = mode
    }

    func handleSceneChange(_ scene: AppScene?) {
        currentScene = scene
        if scene != targetScene {
            controlGeneration = ControlButtonsPlaybackRequestPolicy.generationAfterDeactivation(controlGeneration)
        }
    }

    func toggle() {
        if Self.verbose {
            let asset = playback?.currentURL?.lastPathComponent ?? "nil"
            let isPlaying = playback?.isPlaying ?? false
            let sceneActive = shouldActivateControl
            Self.log.info("\(Self.t)⏯️ Play/Pause tapped; asset=\(asset), isPlaying=\(isPlaying), sceneActive=\(sceneActive)")
        }
        guard let playback else {
            Self.log.error("\(Self.t)播放能力不可用")
            reportUnavailable(operation: "toggle playback")
            return
        }
        // 载入（含 iCloud 下载）期间，播放/暂停按钮改为「取消挂起加载」：
        // 长下载里把整个控制条变成死按钮，等于剥夺用户中止的出口。
        guard !isBusy else {
            playback.cancelPendingLoad()
            return
        }
        // 空仓库里播放是引擎的静默 no-op：必须给新手一句可执行的说明，
        // 而不是让「播放」成为死按钮。
        if playback.currentURL == nil, isRepositoryEmpty {
            toast?.info(String(localized: "Your music library is empty. Add music to start playing.", bundle: .module))
            return
        }
        playback.toggle()
    }

    func previous() {
        if Self.verbose {
            Self.log.info("\(Self.t)⬅️ Previous button tapped")
        }
        guard let asset = playback?.currentURL else {
            reportUnavailable(operation: "play previous", message: String(localized: "There is no current audio file.", bundle: .module))
            return
        }
        handlePreviousRequested(asset)
    }

    func next() {
        if Self.verbose {
            Self.log.info("\(Self.t)➡️ Next button tapped")
        }
        guard let asset = playback?.currentURL else {
            reportUnavailable(operation: "play next", message: String(localized: "There is no current audio file.", bundle: .module))
            return
        }
        handleNextRequested(asset)
    }

    func togglePlayMode() {
        if Self.verbose {
            let mode = playMode.rawValue
            Self.log.info("\(Self.t)🔁 Play mode button tapped; mode=\(mode)")
        }
        guard let playback else {
            reportUnavailable(operation: "change playback mode")
            return
        }
        playback.togglePlayMode()
    }

    func handleNavigationFailure(_ failure: PlaybackNavigationFailure) {
        // 引擎的导航失败同样广播给所有场景的按钮组；非本场景时静默忽略，
        // 否则有声书的合法导航会在音乐按钮组里弹出一条无关错误。
        guard shouldActivateControl else { return }

        let title: String
        switch failure.direction {
        case .previous:
            title = String(localized: "Cannot play previous", bundle: .module)
        case .next:
            title = String(localized: "Cannot play next", bundle: .module)
        }
        Self.log.error("Playback navigation rejected: \(failure.reason)")
        presentError(title: title, message: failure.reason)
    }

    func handlePreviousRequested(_ asset: URL, ignoreSceneCheck: Bool = false) {
        // 引擎的上一曲/下一曲请求会广播给所有场景的按钮组；
        // 非本场景时静默忽略（与有声书侧一致），弹错会打扰其它场景的正常播放。
        guard shouldActivateControl || ignoreSceneCheck else { return }
        guard let playback else {
            reportUnavailable(operation: "play previous")
            return
        }
        guard let navigation else {
            reportUnavailable(
                operation: "play previous",
                message: String(localized: "The audio library navigation service is unavailable.", bundle: .module)
            )
            return
        }

        let generation = controlGeneration
        Task { @MainActor in
            do {
                if let previous = try await navigation.previousURL(before: asset) {
                    guard shouldApply(asset: asset, playback: playback, generation: generation, ignoreSceneCheck: ignoreSceneCheck) else { return }
                    await playback.play(previous)
                    return
                }

                if playback.playMode == .repeatAll, let last = try await navigation.lastURL() {
                    guard shouldApply(asset: asset, playback: playback, generation: generation, ignoreSceneCheck: ignoreSceneCheck) else { return }
                    await playback.play(last)
                } else if playback.playMode == .repeatAll {
                    guard shouldApply(asset: asset, playback: playback, generation: generation, ignoreSceneCheck: ignoreSceneCheck) else { return }
                    await playback.reset()
                    toast?.info(String(localized: "No files in library", bundle: .module))
                } else {
                    // 边界结论同样只对「仍是请求时那首」负责：用户已换曲时，
                    // 这条「没有上一首」不属于当前曲目，不得弹错。
                    guard shouldReport(asset: asset, playback: playback, generation: generation, ignoreSceneCheck: ignoreSceneCheck) else { return }
                    Self.log.error("Previous navigation reached the beginning of the audio library")
                    presentError(title: String(localized: "Cannot play previous", bundle: .module), message: String(localized: "No previous audio file", bundle: .module))
                }
            } catch {
                guard shouldReport(asset: asset, playback: playback, generation: generation, ignoreSceneCheck: ignoreSceneCheck) else { return }
                presentError(title: String(localized: "Cannot play previous", bundle: .module), error: error)
            }
        }
    }

    func handleNextRequested(
        _ asset: URL,
        origin: PlaybackNavigationOrigin = .userAction,
        ignoreSceneCheck: Bool = false
    ) {
        guard shouldActivateControl || ignoreSceneCheck else { return }
        guard let playback else {
            reportUnavailable(operation: "play next")
            return
        }
        guard let navigation else {
            reportUnavailable(
                operation: "play next",
                message: String(localized: "The audio library navigation service is unavailable.", bundle: .module)
            )
            return
        }

        let generation = controlGeneration
        Task { @MainActor in
            do {
                if let next = try await navigation.nextURL(after: asset) {
                    guard shouldApply(asset: asset, playback: playback, generation: generation, ignoreSceneCheck: ignoreSceneCheck) else { return }
                    await playback.play(next)
                    return
                }

                guard playback.playMode == .repeatAll else {
                    // 曲库末尾对自动播完是正常结束，只有用户主动点「下一首」才是失败。
                    guard origin == .userAction else {
                        Self.log.info("Reached the end of the audio library; stopping silently")
                        return
                    }
                    // 边界结论同样只对「仍是请求时那首」负责：用户已换曲时，
                    // 这条「没有下一首」不属于当前曲目，不得弹错。
                    guard shouldReport(asset: asset, playback: playback, generation: generation, ignoreSceneCheck: ignoreSceneCheck) else { return }
                    Self.log.error("Next navigation reached the end of the audio library")
                    presentError(title: String(localized: "Cannot play next", bundle: .module), message: String(localized: "No next audio file", bundle: .module))
                    return
                }

                if let first = try await navigation.firstURL() {
                    guard shouldApply(asset: asset, playback: playback, generation: generation, ignoreSceneCheck: ignoreSceneCheck) else { return }
                    toast?.info(String(localized: "Reached the last track, playing the first", bundle: .module))
                    await playback.play(first)
                } else {
                    guard shouldApply(asset: asset, playback: playback, generation: generation, ignoreSceneCheck: ignoreSceneCheck) else { return }
                    await playback.reset()
                    toast?.info(String(localized: "No files in library", bundle: .module))
                }
            } catch {
                guard shouldReport(asset: asset, playback: playback, generation: generation, ignoreSceneCheck: ignoreSceneCheck) else { return }
                presentError(title: String(localized: "Cannot play next", bundle: .module), error: error)
            }
        }
    }

    func handleStorageLocationDidReset() {
        guard ControlButtonsPlaybackRequestPolicy.shouldResetForStorageLocationChange(isSceneActive: shouldActivateControl),
              let playback else { return }

        let generation = controlGeneration
        Task { @MainActor in
            guard ControlButtonsPlaybackRequestPolicy.shouldApplyStorageReset(
                currentGeneration: controlGeneration,
                requestGeneration: generation,
                isSceneActive: shouldActivateControl
            ) else { return }
            await playback.reset()
        }
    }

    func handleDBDeleted(urlsToDelete: [URL]) {
        guard let playback,
              ControlButtonsPlaybackRequestPolicy.currentAssetAffectedByDeletion(
                currentAsset: playback.currentURL,
                deletedURLs: urlsToDelete
              ) else { return }

        let generation = controlGeneration
        Task { @MainActor in
            guard ControlButtonsPlaybackRequestPolicy.currentAssetAffectedByDeletion(
                currentAsset: playback.currentURL,
                deletedURLs: urlsToDelete
            ) else { return }

            guard shouldActivateControl else {
                await playback.reset()
                return
            }

            do {
                if let navigation, let first = try await navigation.firstURL() {
                    guard ControlButtonsPlaybackRequestPolicy.shouldApplyDeletionRecovery(
                        currentAsset: playback.currentURL,
                        deletedURLs: urlsToDelete,
                        currentGeneration: controlGeneration,
                        requestGeneration: generation
                    ) else { return }
                    toast?.warning(String(localized: "Current file was deleted, playing the first", bundle: .module))
                    await playback.play(first)
                } else {
                    // 没有替代曲目同样可能是过期结论：用户已换到未被删除的曲目时，
                    // 旧恢复任务不得把新选择重置掉。
                    guard ControlButtonsPlaybackRequestPolicy.shouldApplyDeletionRecovery(
                        currentAsset: playback.currentURL,
                        deletedURLs: urlsToDelete,
                        currentGeneration: controlGeneration,
                        requestGeneration: generation
                    ) else { return }
                    await playback.reset()
                    toast?.info(String(localized: "No files in library", bundle: .module))
                }
            } catch {
                guard ControlButtonsPlaybackRequestPolicy.shouldApplyDeletionRecovery(
                    currentAsset: playback.currentURL,
                    deletedURLs: urlsToDelete,
                    currentGeneration: controlGeneration,
                    requestGeneration: generation
                ) else { return }
                await playback.reset()
                presentError(title: String(localized: "Cannot recover deleted audio", bundle: .module), error: error)
            }
        }
    }

    private func shouldApply(
        asset: URL,
        playback: any PlaybackControlCapability,
        generation: Int,
        ignoreSceneCheck: Bool
    ) -> Bool {
        ControlButtonsPlaybackRequestPolicy.shouldApplyNavigationResult(
            requestedAsset: asset,
            currentAsset: playback.currentURL,
            isSceneActive: shouldActivateControl || ignoreSceneCheck,
            currentGeneration: controlGeneration,
            requestGeneration: generation
        )
    }

    private func shouldReport(
        asset: URL,
        playback: any PlaybackControlCapability,
        generation: Int,
        ignoreSceneCheck: Bool
    ) -> Bool {
        ControlButtonsPlaybackRequestPolicy.shouldReportNavigationFailure(
            requestedAsset: asset,
            currentAsset: playback.currentURL,
            isSceneActive: shouldActivateControl || ignoreSceneCheck,
            currentGeneration: controlGeneration,
            requestGeneration: generation
        )
    }

    private func reportUnavailable(operation: String, message: String? = nil) {
        let message = message ?? String(localized: "The playback service is unavailable.", bundle: .module)
        Self.log.error("Cannot \(operation): \(message)")
        presentError(title: String(localized: "Playback controls unavailable", bundle: .module), message: message)
    }

    private func presentError(title: String, error: Error) {
        let description = error.localizedDescription
        let reflected = String(reflecting: error)
        let message = reflected == description || reflected.isEmpty
            ? description
            : "\(description)\n\n\(reflected)"
        presentError(title: title, message: message)
    }

    private func presentError(title: String, message: String) {
        toast?.presentError(
            title: title,
            message: message,
            sourceWindowID: sourceWindowID
        )
    }
}
