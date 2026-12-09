import MagicKit
import ProviderToast
import Foundation
import ProviderAudioNavigation
import ProviderPlayback
import ProviderScene
import Testing
@testable import PluginAudioControlButtons

@Test func navigationOnlyAppliesToTheRequestedCurrentAsset() {
    let requested = URL(fileURLWithPath: "/tmp/requested.mp3")
    let switched = URL(fileURLWithPath: "/tmp/switched.mp3")

    #expect(ControlButtonsPlaybackRequestPolicy.shouldApplyNavigationResult(
        requestedAsset: requested,
        currentAsset: requested,
        isSceneActive: true
    ))
    #expect(!ControlButtonsPlaybackRequestPolicy.shouldApplyNavigationResult(
        requestedAsset: requested,
        currentAsset: switched,
        isSceneActive: true
    ))
    #expect(!ControlButtonsPlaybackRequestPolicy.shouldApplyNavigationResult(
        requestedAsset: requested,
        currentAsset: requested,
        isSceneActive: false
    ))
}

@Test func deletionMatchesTheCurrentAssetButNotAnotherAsset() {
    let current = URL(fileURLWithPath: "/tmp/current.mp3")
    let other = URL(fileURLWithPath: "/tmp/other.mp3")

    #expect(ControlButtonsPlaybackRequestPolicy.currentAssetAffectedByDeletion(
        currentAsset: current,
        deletedURLs: [current]
    ))
    #expect(!ControlButtonsPlaybackRequestPolicy.currentAssetAffectedByDeletion(
        currentAsset: current,
        deletedURLs: [other]
    ))
}

@Test func deactivationInvalidatesPendingRequests() {
    let generation = ControlButtonsPlaybackRequestPolicy.generationAfterDeactivation(2)

    #expect(generation == 3)
    #expect(!ControlButtonsPlaybackRequestPolicy.shouldApplyNavigationResult(
        requestedAsset: URL(fileURLWithPath: "/tmp/requested.mp3"),
        currentAsset: URL(fileURLWithPath: "/tmp/requested.mp3"),
        isSceneActive: true,
        currentGeneration: generation,
        requestGeneration: 2
    ))
}

// MARK: - ViewModel 集成

@MainActor
private final class PlaybackProbe: PlaybackControlCapability {
    var currentURL: URL?
    var playMode: PlaybackMode = .sequence
    var isPlaying = false
    var toggleCount = 0
    var cancelPendingLoadCount = 0
    var togglePlayModeCount = 0
    var playedURLs: [URL] = []
    var resetCount = 0
    private var observers: [UUID: (PlaybackControlEvent) -> Void] = [:]

    func toggle() { toggleCount += 1 }
    func cancelPendingLoad() { cancelPendingLoadCount += 1 }
    func togglePlayMode() { togglePlayModeCount += 1 }
    func play(_ url: URL) async { playedURLs.append(url); currentURL = url }
    func reset() async { resetCount += 1 }

    @discardableResult
    func addObserver(
        _ callback: @escaping (PlaybackControlEvent) -> Void
    ) -> any PlaybackControlObserverHandle {
        observers[UUID()] = callback
        return NoopControlObserverHandle()
    }

    func emit(_ event: PlaybackControlEvent) {
        for callback in Array(observers.values) { callback(event) }
    }
}

@MainActor
private final class NoopControlObserverHandle: PlaybackControlObserverHandle {
    func cancel() {}
}

@MainActor
private final class NavigationProbe: TrackNavigationCapability {
    var nextResult: Result<URL?, Error> = .success(nil)
    var previousResult: Result<URL?, Error> = .success(nil)
    var firstURLValue: URL?
    var lastURLValue: URL?

    func nextURL(after current: URL) async throws -> URL? { try nextResult.get() }
    func previousURL(before current: URL) async throws -> URL? { try previousResult.get() }
    func firstURL() async throws -> URL? { firstURLValue }
    func lastURL() async throws -> URL? { lastURLValue }
}

@MainActor
private final class ToastProbe: PlaybackControlToastCapability {
    var errors: [(title: String, message: String, sourceWindowID: String?)] = []
    var infos: [String] = []
    var warnings: [String] = []

    func info(_ message: String) { infos.append(message) }
    func warning(_ message: String) { warnings.append(message) }
    func presentError(title: String, message: String, sourceWindowID: String?) {
        errors.append((title, message, sourceWindowID))
    }
}

private enum SuspendedNavigationError: Error {
    case expected
}

/// 挂起式导航探针：请求在测试显式恢复之前不返回，用于复现
/// 「结果回来时用户已换曲 / 世代已失效」的过期场景。
@MainActor
private final class SuspendingNavigationProbe: TrackNavigationCapability {
    var nextCallCount = 0
    var previousCallCount = 0
    var firstCallCount = 0

    private var pendingNext: CheckedContinuation<URL?, Error>?
    private var pendingPrevious: CheckedContinuation<URL?, Error>?
    private var pendingFirst: CheckedContinuation<URL?, Error>?

    func nextURL(after current: URL) async throws -> URL? {
        nextCallCount += 1
        return try await withCheckedThrowingContinuation { pendingNext = $0 }
    }

    func previousURL(before current: URL) async throws -> URL? {
        previousCallCount += 1
        return try await withCheckedThrowingContinuation { pendingPrevious = $0 }
    }

    func firstURL() async throws -> URL? {
        firstCallCount += 1
        return try await withCheckedThrowingContinuation { pendingFirst = $0 }
    }

    func lastURL() async throws -> URL? { nil }

    func resumeNext(with result: Result<URL?, Error>) {
        let continuation = pendingNext
        pendingNext = nil
        continuation?.resume(with: result)
    }

    func resumePrevious(with result: Result<URL?, Error>) {
        let continuation = pendingPrevious
        pendingPrevious = nil
        continuation?.resume(with: result)
    }

    func resumeFirst(with result: Result<URL?, Error>) {
        let continuation = pendingFirst
        pendingFirst = nil
        continuation?.resume(with: result)
    }
}

@MainActor
private final class EnvironmentProbe: PlaybackEnvironmentCapability {
    var currentScene: AppScene?

    init(currentScene: AppScene?) {
        self.currentScene = currentScene
    }

    @discardableResult
    func addObserver(
        _ callback: @escaping (PlaybackEnvironmentEvent) -> Void
    ) -> any PlaybackEnvironmentObserverHandle {
        NoopEnvironmentObserverHandle()
    }
}

@MainActor
private final class NoopEnvironmentObserverHandle: PlaybackEnvironmentObserverHandle {
    func cancel() {}
}

// MARK: - Adapter 转发

/// 验证 Adapter 把内核 Provider 事件翻译为能力事件，并正确过滤无关事件。
@MainActor
struct ControlButtonsCapabilityAdapterTests {
    /// 内核 `PlaybackProviding` 的最小实现：用于验证事件翻译。
    private final class PlaybackProviderStub: PlaybackProviding {
        var state: PlaybackStatus = .paused
        var currentURL: URL?
        var currentTime: TimeInterval = 0
        var duration: TimeInterval = 0
        var progress: Double = 0
        var playMode: PlaybackMode = .sequence
        var likedAssets: Set<URL> = []
        var isPlaying: Bool { state.isPlaying }
        var hasAsset: Bool { currentURL != nil }

        private var callbacks: [UUID: (PlaybackProvidingEvent) -> Void] = [:]

        func play(_ url: URL) async {}
        func pause() {}
        func toggle() {}
        func seek(toProgress progress: Double) {}
        func seek(toTime time: TimeInterval) {}
        func next() {}
        func previous() {}
        func setPlayMode(_ mode: PlaybackMode) {}
        func toggleCurrentLike() {}
        func togglePlayMode() {}
        func reset() async {}

        @discardableResult
        func addObserver(
            _ callback: @escaping (PlaybackProvidingEvent) -> Void
        ) -> any PlaybackProvidingObserverHandle {
            let id = UUID()
            callbacks[id] = callback
            return StubHandle { [weak self] in self?.callbacks[id] = nil }
        }

        func emit(_ event: PlaybackProvidingEvent) {
            for callback in Array(callbacks.values) { callback(event) }
        }
    }

    private final class StubHandle: PlaybackProvidingObserverHandle {
        private let onCancel: () -> Void
        init(onCancel: @escaping () -> Void) { self.onCancel = onCancel }
        func cancel() { onCancel() }
    }

    @Test
    func forwardsConsumedEventsAndDropsOthers() {
        let provider = PlaybackProviderStub()
        let capability = PlaybackControlCapabilityAdapter(playback: provider)
        var received: [String] = []
        let handle = capability.addObserver { event in
            switch event {
            case .stateChanged: received.append("state")
            case .playModeChanged: received.append("mode")
            case .previousRequested: received.append("prev")
            case .nextRequested: received.append("next")
            case .navigationFailed: received.append("navFailed")
            }
        }

        let asset = URL(fileURLWithPath: "/tmp/a.mp3")
        provider.emit(.stateChanged(.playing))
        provider.emit(.playModeChanged(.shuffle))
        provider.emit(.previousRequested(asset))
        provider.emit(.nextRequested(asset: asset, origin: .userAction))
        provider.emit(.navigationFailed(
            PlaybackNavigationFailure(direction: .next, reason: "reached end")
        ))
        // 以下事件控制按钮不消费，应在能力边界被丢弃。
        provider.emit(.assetChanged(asset))
        provider.emit(.timeChanged(currentTime: 1, progress: 0.1))
        provider.emit(.likeStatusChanged(asset: asset, isLiked: true))

        #expect(received == ["state", "mode", "prev", "next", "navFailed"])

        handle.cancel()
        handle.cancel()
        provider.emit(.stateChanged(.paused))
        #expect(received == ["state", "mode", "prev", "next", "navFailed"])
    }

    @Test
    func degradesGracefullyWhenPlaybackProviderIsAbsent() {
        let capability = PlaybackControlCapabilityAdapter(playback: nil)

        #expect(capability.currentURL == nil)
        #expect(!capability.isPlaying)
        #expect(capability.playMode == .sequence)
        // 退化态下控制与订阅不应崩溃。
        capability.toggle()
        capability.togglePlayMode()
        capability.addObserver { _ in }.cancel()
    }
}

@MainActor
struct ControlButtonsViewModelTests {
    @Test
    func initReflectsPlaybackState() {
        let playback = PlaybackProbe()
        playback.isPlaying = true
        playback.playMode = .shuffle
        let viewModel = ControlButtonsViewModel(
            playback: playback,
            targetScene: .music,
            currentScene: .music
        )
        #expect(viewModel.isPlaying)
        #expect(viewModel.playMode == .shuffle)
        #expect(viewModel.shouldActivateControl)
    }

    @Test
    func sceneMismatchDeactivatesControl() {
        let viewModel = ControlButtonsViewModel(
            playback: nil,
            targetScene: .music,
            currentScene: .audiobooks
        )
        #expect(!viewModel.shouldActivateControl)
    }

    @Test
    func applyStateChangedTracksPlaying() {
        let viewModel = ControlButtonsViewModel(playback: nil, targetScene: .music)
        viewModel.applyStateChanged(.playing)
        #expect(viewModel.isPlaying)
        viewModel.applyStateChanged(.paused)
        #expect(!viewModel.isPlaying)
        viewModel.applyStateChanged(.idle)
        #expect(!viewModel.isPlaying)
    }

    /// 回归 #113：载入（iCloud 下载）期间，播放/暂停按钮改为取消挂起加载，
    /// 而不是被禁用后毫无反应。
    @Test
    func busyPlayPauseCancelsThePendingLoadInsteadOfToggling() {
        let probe = PlaybackProbe()
        let viewModel = ControlButtonsViewModel(playback: probe, targetScene: .music)
        viewModel.applyStateChanged(.loading(.downloading(0.3)))

        #expect(viewModel.isBusy)
        viewModel.toggle()

        #expect(probe.cancelPendingLoadCount == 1)
        #expect(probe.toggleCount == 0)

        viewModel.applyStateChanged(.playing)
        viewModel.toggle()
        #expect(probe.toggleCount == 1)
    }

    /// 音乐场景的失败由封面区的错误条就地展示，绝不弹模态。
    ///
    /// 回归：iCloud 下载失败时曾弹出全窗口模态提示，遮罩挡住整个播放器
    /// 并吞掉点击，用户感受到的是「整个 App 卡死」。
    @Test
    func playbackFailureInMusicSceneIsShownInHeroNotModal() {
        let toast = ToastProbe()
        let viewModel = ControlButtonsViewModel(
            playback: nil,
            toast: toast,
            targetScene: .music
        )

        viewModel.applyStateChanged(.failed(.iCloudDownloadFailed("timed out")))
        viewModel.applyStateChanged(.failed(.invalidAsset))
        viewModel.applyStateChanged(.failed(.noAsset))

        #expect(toast.errors.isEmpty, "音乐场景的失败应交给 Hero 区展示，不得弹模态")
        #expect(!viewModel.isPlaying)
        #expect(!viewModel.isBusy)
    }

    @Test
    func iCloudFailureOutsideTargetScenePresentsNoError() {
        let toast = ToastProbe()
        let viewModel = ControlButtonsViewModel(
            playback: nil,
            toast: toast,
            targetScene: .music,
            currentScene: .music
        )
        viewModel.handleSceneChange(.audiobooks)

        // 有声书的 iCloud 载入失败会经同一个播放 Provider 广播过来，
        // 但提示归有声书自己的横幅，音乐按钮组不得弹模态。
        viewModel.applyStateChanged(.failed(.iCloudDownloadFailed("timed out")))
        #expect(toast.errors.isEmpty)

        // 其它失败在有声书场景仍要提示，避免静默失败。
        viewModel.applyStateChanged(.failed(.invalidAsset))
        #expect(toast.errors.count == 1)
    }

    /// 回归：有声书章节播完时，引擎向所有观察者广播 nextRequested；
    /// 音乐按钮组不在自己的场景，应静默忽略，不得弹「音乐场景未激活」错误。
    @Test
    func engineNextRequestOutsideMusicSceneIsIgnoredSilently() async throws {
        let playback = PlaybackProbe()
        let chapter = URL(fileURLWithPath: "/tmp/books/Novel/01.m4b")
        playback.currentURL = chapter
        let navigation = NavigationProbe()
        navigation.nextResult = .success(URL(fileURLWithPath: "/tmp/music/next.mp3"))
        let toast = ToastProbe()
        let environment = EnvironmentProbe(currentScene: .audiobooks)

        let viewModel = ControlButtonsViewModel(
            playback: playback,
            navigation: navigation,
            toast: toast,
            targetScene: .music
        )
        let observer = ControlButtonsObserver(
            playback: playback,
            environment: environment,
            viewModel: viewModel
        )
        defer { observer.cancel() }

        playback.emit(.nextRequested(asset: chapter, origin: .automaticCompletion))

        try await Task.sleep(for: .milliseconds(50))
        #expect(toast.errors.isEmpty)
        #expect(playback.playedURLs.isEmpty)
    }

    /// 回归：previousRequested 广播同理，非音乐场景不得弹错也不得导航。
    @Test
    func enginePreviousRequestOutsideMusicSceneIsIgnoredSilently() async throws {
        let playback = PlaybackProbe()
        let chapter = URL(fileURLWithPath: "/tmp/books/Novel/02.m4b")
        playback.currentURL = chapter
        let navigation = NavigationProbe()
        navigation.previousResult = .success(URL(fileURLWithPath: "/tmp/music/prev.mp3"))
        let toast = ToastProbe()
        let environment = EnvironmentProbe(currentScene: .audiobooks)

        let viewModel = ControlButtonsViewModel(
            playback: playback,
            navigation: navigation,
            toast: toast,
            targetScene: .music
        )
        let observer = ControlButtonsObserver(
            playback: playback,
            environment: environment,
            viewModel: viewModel
        )
        defer { observer.cancel() }

        playback.emit(.previousRequested(chapter))

        try await Task.sleep(for: .milliseconds(50))
        #expect(toast.errors.isEmpty)
        #expect(playback.playedURLs.isEmpty)
    }

    @Test
    func sceneChangeInvalidatesPendingNavigation() async throws {
        let playback = PlaybackProbe()
        let current = URL(fileURLWithPath: "/tmp/current.mp3")
        let next = URL(fileURLWithPath: "/tmp/next.mp3")
        playback.currentURL = current
        let navigation = NavigationProbe()
        navigation.nextResult = .success(next)

        let viewModel = ControlButtonsViewModel(
            playback: playback,
            navigation: navigation,
            targetScene: .music,
            currentScene: .music
        )
        viewModel.handleNextRequested(current)
        // 导航尚未完成时切走场景 → 代际失效。
        viewModel.handleSceneChange(.audiobooks)

        try await Task.sleep(for: .milliseconds(50))
        #expect(playback.playedURLs.isEmpty)
    }

    @Test
    func nextNavigatesAndPlays() async throws {
        let playback = PlaybackProbe()
        let current = URL(fileURLWithPath: "/tmp/current.mp3")
        let next = URL(fileURLWithPath: "/tmp/next.mp3")
        playback.currentURL = current
        let navigation = NavigationProbe()
        navigation.nextResult = .success(next)

        let viewModel = ControlButtonsViewModel(
            playback: playback,
            navigation: navigation,
            targetScene: .music,
            currentScene: .music
        )
        viewModel.handleNextRequested(current)

        await DeterministicWait.expect(
            "playback.playedURLs 应非空",
            timeout: 2.0
        ) { !playback.playedURLs.isEmpty }
        #expect(playback.playedURLs == [next])
    }

    @Test
    func nextAtEndWithoutRepeatAllPresentsError() async throws {
        let playback = PlaybackProbe()
        let current = URL(fileURLWithPath: "/tmp/current.mp3")
        playback.currentURL = current
        playback.playMode = .sequence
        let navigation = NavigationProbe()
        navigation.nextResult = .success(nil)
        let toast = ToastProbe()

        let viewModel = ControlButtonsViewModel(
            playback: playback,
            navigation: navigation,
            toast: toast,
            targetScene: .music,
            currentScene: .music
        )
        viewModel.handleNextRequested(current, origin: .userAction)

        await DeterministicWait.expect(
            "toast.errors 应非空",
            timeout: 2.0
        ) { !toast.errors.isEmpty }
        #expect(!toast.errors.isEmpty)
        #expect(playback.playedURLs.isEmpty)
    }

    /// #95 回归：最后一首自然播完是正常结束，不得弹出「Cannot play next」。
    @Test
    func automaticCompletionAtEndOfLibraryStopsSilently() async throws {
        let playback = PlaybackProbe()
        let current = URL(fileURLWithPath: "/tmp/last.mp3")
        playback.currentURL = current
        playback.playMode = .sequence
        let navigation = NavigationProbe()
        navigation.nextResult = .success(nil)
        let toast = ToastProbe()

        let viewModel = ControlButtonsViewModel(
            playback: playback,
            navigation: navigation,
            toast: toast,
            targetScene: .music,
            currentScene: .music
        )
        viewModel.handleNextRequested(current, origin: .automaticCompletion)

        try await Task.sleep(for: .milliseconds(50))
        #expect(toast.errors.isEmpty, "曲库末尾自然播完被当成了导航失败：\(toast.errors)")
        #expect(playback.playedURLs.isEmpty)
    }

    /// 自动播完仍要照常推进到下一首。
    @Test
    func automaticCompletionStillAdvancesToNextTrack() async throws {
        let playback = PlaybackProbe()
        let current = URL(fileURLWithPath: "/tmp/current.mp3")
        let next = URL(fileURLWithPath: "/tmp/next.mp3")
        playback.currentURL = current
        let navigation = NavigationProbe()
        navigation.nextResult = .success(next)
        let toast = ToastProbe()

        let viewModel = ControlButtonsViewModel(
            playback: playback,
            navigation: navigation,
            toast: toast,
            targetScene: .music,
            currentScene: .music
        )
        viewModel.handleNextRequested(current, origin: .automaticCompletion)

        await DeterministicWait.expect(
            "playback.playedURLs 应非空",
            timeout: 2.0
        ) { !playback.playedURLs.isEmpty }
        #expect(playback.playedURLs == [next])
        #expect(toast.errors.isEmpty)
    }

    /// #82 回归：引擎的导航失败同样广播给所有场景，音乐按钮组不在自己的
    /// 场景时不得替有声书弹错误。
    @Test
    func engineNavigationFailureOutsideMusicSceneIsIgnoredSilently() {
        let toast = ToastProbe()
        let viewModel = ControlButtonsViewModel(
            playback: PlaybackProbe(),
            toast: toast,
            targetScene: .music,
            currentScene: .audiobooks
        )

        viewModel.handleNavigationFailure(
            PlaybackNavigationFailure(direction: .next, reason: "No media is currently loaded")
        )

        #expect(toast.errors.isEmpty)
    }

    @Test
    func previousAtStartWithoutRepeatAllPresentsError() async throws {
        let playback = PlaybackProbe()
        let current = URL(fileURLWithPath: "/tmp/current.mp3")
        playback.currentURL = current
        let navigation = NavigationProbe()
        navigation.previousResult = .success(nil)
        let toast = ToastProbe()

        let viewModel = ControlButtonsViewModel(
            playback: playback,
            navigation: navigation,
            toast: toast,
            targetScene: .music,
            currentScene: .music
        )
        viewModel.handlePreviousRequested(current)

        await DeterministicWait.expect(
            "toast.errors 应非空",
            timeout: 2.0
        ) { !toast.errors.isEmpty }
        #expect(!toast.errors.isEmpty)
        #expect(playback.playedURLs.isEmpty)
    }

    @Test
    func nextWithRepeatAllFallsBackToFirst() async throws {
        let playback = PlaybackProbe()
        let current = URL(fileURLWithPath: "/tmp/current.mp3")
        let first = URL(fileURLWithPath: "/tmp/first.mp3")
        playback.currentURL = current
        playback.playMode = .repeatAll
        let navigation = NavigationProbe()
        navigation.nextResult = .success(nil)
        navigation.firstURLValue = first

        let viewModel = ControlButtonsViewModel(
            playback: playback,
            navigation: navigation,
            targetScene: .music,
            currentScene: .music
        )
        viewModel.handleNextRequested(current)

        await DeterministicWait.expect(
            "playback.playedURLs 应非空",
            timeout: 2.0
        ) { !playback.playedURLs.isEmpty }
        #expect(playback.playedURLs == [first])
    }

    @Test
    func previousWithoutCapabilityReportsUnavailable() {
        let toast = ToastProbe()
        let viewModel = ControlButtonsViewModel(
            playback: nil,
            navigation: nil,
            toast: toast,
            targetScene: .music,
            currentScene: .music
        )
        viewModel.previous()
        #expect(!toast.errors.isEmpty)
    }

    @Test
    func toggleWithoutCapabilityReportsUnavailable() {
        let toast = ToastProbe()
        let viewModel = ControlButtonsViewModel(
            playback: nil,
            toast: toast,
            targetScene: .music,
            currentScene: .music
        )
        viewModel.toggle()
        #expect(!toast.errors.isEmpty)
    }

    /// #131 回归：空仓库里点播放不能什么都不发生。
    @Test
    func playWithEmptyLibraryPresentsGuidanceInsteadOfSilence() {
        let playback = PlaybackProbe()
        let toast = ToastProbe()
        let viewModel = ControlButtonsViewModel(
            playback: playback,
            toast: toast,
            targetScene: .music,
            currentScene: .music
        )
        viewModel.applyRepositoryState(.empty)

        viewModel.toggle()

        #expect(playback.toggleCount == 0)
        #expect(toast.infos.count == 1)
    }

    /// 空仓库引导不得影响正常播放路径。
    @Test
    func playWithNonEmptyLibraryStillTogglesPlayback() {
        let playback = PlaybackProbe()
        let toast = ToastProbe()
        let viewModel = ControlButtonsViewModel(
            playback: playback,
            toast: toast,
            targetScene: .music,
            currentScene: .music
        )
        viewModel.applyRepositoryState(.filled)

        viewModel.toggle()

        #expect(playback.toggleCount == 1)
        #expect(toast.infos.isEmpty)
    }

    @Test
    func deletionOfCurrentAssetResetsPlayback() async throws {
        let playback = PlaybackProbe()
        let current = URL(fileURLWithPath: "/tmp/deleted.mp3")
        playback.currentURL = current

        let viewModel = ControlButtonsViewModel(
            playback: playback,
            navigation: nil,
            targetScene: .music,
            currentScene: .music
        )
        viewModel.handleDBDeleted(urlsToDelete: [current])

        await DeterministicWait.expect(
            "playback.resetCount 应大于 0",
            timeout: 2.0
        ) { playback.resetCount != 0 }
        #expect(playback.resetCount == 1)
    }

    @Test
    func deletionOfUnrelatedAssetIsIgnored() async throws {
        let playback = PlaybackProbe()
        playback.currentURL = URL(fileURLWithPath: "/tmp/kept.mp3")

        let viewModel = ControlButtonsViewModel(
            playback: playback,
            navigation: nil,
            targetScene: .music,
            currentScene: .music
        )
        viewModel.handleDBDeleted(urlsToDelete: [URL(fileURLWithPath: "/tmp/other.mp3")])

        try await Task.sleep(for: .milliseconds(50))
        #expect(playback.resetCount == 0)
    }

    /// #50 回归：请求期间用户已换曲时，旧的「没有上一首」边界结论不属于
    /// 当前曲目，不得弹错。
    @Test
    func stalePreviousBoundaryResultIsNotReported() async throws {
        let playback = PlaybackProbe()
        let current = URL(fileURLWithPath: "/tmp/current.mp3")
        let switched = URL(fileURLWithPath: "/tmp/switched.mp3")
        playback.currentURL = current
        playback.playMode = .sequence
        let navigation = SuspendingNavigationProbe()
        let toast = ToastProbe()

        let viewModel = ControlButtonsViewModel(
            playback: playback,
            navigation: navigation,
            toast: toast,
            targetScene: .music,
            currentScene: .music
        )
        viewModel.handlePreviousRequested(current)

        await DeterministicWait.expect(
            "previousURL 请求应已发起",
            timeout: 2.0
        ) { navigation.previousCallCount > 0 }
        playback.currentURL = switched
        navigation.resumePrevious(with: .success(nil))

        try await Task.sleep(for: .milliseconds(50))
        #expect(toast.errors.isEmpty, "过期的边界结论不得弹错：\(toast.errors)")
        #expect(playback.playedURLs.isEmpty)
    }

    /// #50 回归：下一首边界同理。
    @Test
    func staleNextBoundaryResultIsNotReported() async throws {
        let playback = PlaybackProbe()
        let current = URL(fileURLWithPath: "/tmp/current.mp3")
        let switched = URL(fileURLWithPath: "/tmp/switched.mp3")
        playback.currentURL = current
        playback.playMode = .sequence
        let navigation = SuspendingNavigationProbe()
        let toast = ToastProbe()

        let viewModel = ControlButtonsViewModel(
            playback: playback,
            navigation: navigation,
            toast: toast,
            targetScene: .music,
            currentScene: .music
        )
        viewModel.handleNextRequested(current, origin: .userAction)

        await DeterministicWait.expect(
            "nextURL 请求应已发起",
            timeout: 2.0
        ) { navigation.nextCallCount > 0 }
        playback.currentURL = switched
        navigation.resumeNext(with: .success(nil))

        try await Task.sleep(for: .milliseconds(50))
        #expect(toast.errors.isEmpty, "过期的边界结论不得弹错：\(toast.errors)")
        #expect(playback.playedURLs.isEmpty)
    }

    /// #51 回归：恢复查询期间用户已换到未被删除的曲目，旧任务不得重置新选择。
    @Test
    func staleDeletionRecoveryWithoutReplacementDoesNotResetNewSelection() async throws {
        let playback = PlaybackProbe()
        let deleted = URL(fileURLWithPath: "/tmp/deleted.mp3")
        let switched = URL(fileURLWithPath: "/tmp/kept.mp3")
        playback.currentURL = deleted
        let navigation = SuspendingNavigationProbe()
        let toast = ToastProbe()

        let viewModel = ControlButtonsViewModel(
            playback: playback,
            navigation: navigation,
            toast: toast,
            targetScene: .music,
            currentScene: .music
        )
        viewModel.handleDBDeleted(urlsToDelete: [deleted])

        await DeterministicWait.expect(
            "firstURL 查询应已发起",
            timeout: 2.0
        ) { navigation.firstCallCount > 0 }
        playback.currentURL = switched
        navigation.resumeFirst(with: .success(nil))

        try await Task.sleep(for: .milliseconds(50))
        #expect(playback.resetCount == 0, "过期的删除恢复不得重置新选择")
        #expect(toast.infos.isEmpty)
        #expect(toast.errors.isEmpty)
    }

    /// #51 回归：恢复查询抛错时同样不得重置新选择，也不得弹错。
    @Test
    func staleDeletionRecoveryErrorDoesNotResetNewSelection() async throws {
        let playback = PlaybackProbe()
        let deleted = URL(fileURLWithPath: "/tmp/deleted.mp3")
        let switched = URL(fileURLWithPath: "/tmp/kept.mp3")
        playback.currentURL = deleted
        let navigation = SuspendingNavigationProbe()
        let toast = ToastProbe()

        let viewModel = ControlButtonsViewModel(
            playback: playback,
            navigation: navigation,
            toast: toast,
            targetScene: .music,
            currentScene: .music
        )
        viewModel.handleDBDeleted(urlsToDelete: [deleted])

        await DeterministicWait.expect(
            "firstURL 查询应已发起",
            timeout: 2.0
        ) { navigation.firstCallCount > 0 }
        playback.currentURL = switched
        navigation.resumeFirst(with: .failure(SuspendedNavigationError.expected))

        try await Task.sleep(for: .milliseconds(50))
        #expect(playback.resetCount == 0, "过期的删除恢复不得重置新选择")
        #expect(toast.errors.isEmpty)
    }
}
