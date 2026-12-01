import ProviderDocsView
import ProviderPlayback
import ProviderAudioLibrary
import ProviderScene
import KernelCore
import ProviderPlugin
import KitAppEvents
import SwiftUI
import Testing
@testable import PluginPlaybackHero

@MainActor
private final class PlaybackStub: PlaybackProviding {
    var state: PlaybackStatus = .paused
    var currentURL: URL? = URL(fileURLWithPath: "/library/track.mp3")
    var currentTime: TimeInterval = 3
    var duration: TimeInterval = 30
    var progress: Double = 0.1
    var playMode: PlaybackMode = .sequence
    var likedAssets: Set<URL> = []
    var isPlaying: Bool { state.isPlaying }
    var hasAsset: Bool { currentURL != nil }
    private let observers = PlaybackObserverStore<PlaybackProvidingEvent>()
    private(set) var playedURLs: [URL] = []
    private(set) var retriedLoadCount = 0

    func play(_ url: URL) async {
        playedURLs.append(url)
        currentURL = url
    }
    func pause() {}
    func toggle() {}
    func seek(toProgress progress: Double) {}
    func seek(toTime time: TimeInterval) {}
    func next() {}
    func previous() {}
    func setPlayMode(_ mode: PlaybackMode) { playMode = mode }
    func toggleCurrentLike() {}
    func togglePlayMode() {}

    func retryLastFailedLoad() async {
        retriedLoadCount += 1
    }

    func addObserver(
        _ callback: @escaping (PlaybackProvidingEvent) -> Void
    ) -> any PlaybackProvidingObserverHandle {
        observers.add(callback)
    }

    func send(_ event: PlaybackProvidingEvent) {
        observers.send(event)
    }
}

@MainActor
private final class MediaStub: PlaybackMediaProviding {
    private(set) var makeMediaViewCallCount = 0

    func makeMediaView() -> AnyView {
        makeMediaViewCallCount += 1
        return AnyView(Text("Artwork"))
    }

    func localizedStateText(for state: PlaybackStatus) -> String {
        "state:\(String(describing: state))"
    }

    /// 引擎侧的下载标签是纯文案（不含百分比），此处与真实实现保持一致。
    func localizedDownloadingLabel() -> String {
        "downloading"
    }

    func localizedFailureText(for failure: PlaybackFailure) -> String {
        "failure:\(String(describing: failure))"
    }
}

@MainActor
private final class AudioLibraryStub: AudioLibraryProviding {
    private var observers: [UUID: (AudioLibraryProvidingEvent) -> Void] = [:]

    /// 仓库的扫描结论（三态）。默认「还没扫过」，与真实数据层的初值一致。
    var scanState: AudioRepositoryScanState = .unknown

    var audioDisk: URL? { nil }
    var supportedExtensions: [String] { [] }
    var isAvailable: Bool { true }

    var isRepositoryEmpty: Bool { scanState == .empty }
    var repositoryScanState: AudioRepositoryScanState { scanState }

    func totalCount() async -> Int { 0 }
    func allURLs(reason: String) async -> [URL] { [] }
    func urls(offset: Int, limit: Int, reason: String) async -> [URL] { [] }
    func contains(_ url: URL) async -> Bool { false }
    func delete(urls: [URL], verbose: Bool) async throws {}
    func sync(urls: [URL], verbose: Bool, isFirst: Bool) async {}
    func sort(url: URL?, reason: String) async {}
    func sortRandom(url: URL?, reason: String, verbose: Bool) async throws {}

    func addObserver(
        _ callback: @escaping (AudioLibraryProvidingEvent) -> Void
    ) -> any AudioLibraryProvidingObserverHandle {
        let id = UUID()
        observers[id] = callback
        return AudioLibraryObserverHandle { [weak self] in self?.observers[id] = nil }
    }

    func send(_ event: AudioLibraryProvidingEvent) {
        for observer in observers.values {
            observer(event)
        }
    }
}

@MainActor
private final class AudioLibraryObserverHandle: AudioLibraryProvidingObserverHandle {
    private var onCancel: (() -> Void)?

    init(onCancel: @escaping () -> Void) {
        self.onCancel = onCancel
    }

    func cancel() {
        onCancel?()
        onCancel = nil
    }
}

@MainActor
private final class SceneStub: SceneProviding {
    @Published private(set) var currentScene: AppScene?
    private var observers: [UUID: (SceneProvidingEvent) -> Void] = [:]

    var scenes: [AppScene] { AppScene.allCases }

    init(currentScene: AppScene?) {
        self.currentScene = currentScene
    }

    func setCurrentScene(_ scene: AppScene) {
        currentScene = scene
        for observer in observers.values {
            observer(.selectionChanged(scene: scene))
        }
    }

    func restoreCurrentScene() {}

    func addObserver(
        _ callback: @escaping (SceneProvidingEvent) -> Void
    ) -> any SceneProvidingObserverHandle {
        let id = UUID()
        observers[id] = callback
        return SceneObserverHandle { [weak self] in self?.observers[id] = nil }
    }
}

@MainActor
private final class SceneObserverHandle: SceneProvidingObserverHandle {
    private var onCancel: (() -> Void)?

    init(onCancel: @escaping () -> Void) {
        self.onCancel = onCancel
    }

    func cancel() {
        onCancel?()
        onCancel = nil
    }
}

@MainActor
struct PlaybackHeroTests {
    @Test
    func viewModelUsesPlaybackAndMediaProvidersDirectly() {
        let playback = PlaybackStub()
        let media = MediaStub()
        // ViewModel 以 `weak` 持有能力 Adapter，故测试需自行持有，否则能力会被释放。
        let playbackCapability = HeroPlaybackCapabilityAdapter(playback: playback)
        let mediaCapability = HeroMediaCapabilityAdapter(media: media)
        let viewModel = PlaybackHeroViewModel(playback: playbackCapability, media: mediaCapability)
        #expect(viewModel.currentURL == playback.currentURL)
        #expect(viewModel.state == .paused)
        #expect(viewModel.localizedStateText() == "state:paused")
        _ = viewModel.makeMediaView()
        #expect(media.makeMediaViewCallCount == 1)

        let fallback = PlaybackHeroViewModel(playback: playbackCapability)
        let failedState = PlaybackStatus.failed(.noAsset)
        fallback.applyStateChanged(failedState)
        #expect(fallback.localizedStateText() == String(describing: failedState))
        _ = fallback.makeMediaView()
    }

    /// Hero 圆环底部小字只显示「正在下载」，不带百分比。
    ///
    /// 圆环中心已单独显示百分比（如 14%），底部小字若复用带百分比的状态文案
    /// 会变成「正在下载 14%」，同一屏出现两个百分比。
    @Test
    func downloadLabelCarriesNoPercentage() {
        let playback = PlaybackStub()
        playback.state = .loading(.downloading(0.14))
        let media = MediaStub()
        // ViewModel 以 `weak` 持有能力 Adapter，故测试需自行持有，否则能力会被释放。
        let playbackCapability = HeroPlaybackCapabilityAdapter(playback: playback)
        let mediaCapability = HeroMediaCapabilityAdapter(media: media)
        let viewModel = PlaybackHeroViewModel(playback: playbackCapability, media: mediaCapability)

        #expect(viewModel.localizedDownloadingLabel() == "downloading")
        #expect(!viewModel.localizedDownloadingLabel().contains("%"))

        // 引擎缺席时回落到插件自带的本地化文案，同样不带百分比。
        let fallback = PlaybackHeroViewModel(playback: playbackCapability)
        #expect(!fallback.localizedDownloadingLabel().isEmpty)
        #expect(!fallback.localizedDownloadingLabel().contains("%"))
    }

    @Test
    func viewModelInitializesFromProvidersAndTracksPlaybackChanges() {
        let playback = PlaybackStub()
        playback.currentURL = URL(fileURLWithPath: "/library/current.flac")
        playback.state = .loading(.downloading(0.4))
        let media = MediaStub()
        // ViewModel 以 `weak` 持有能力 Adapter，故测试需自行持有，否则能力会被释放。
        let playbackCapability = HeroPlaybackCapabilityAdapter(playback: playback)
        let mediaCapability = HeroMediaCapabilityAdapter(media: media)
        let viewModel = PlaybackHeroViewModel(playback: playbackCapability, media: mediaCapability)

        #expect(viewModel.currentURL == playback.currentURL)
        #expect(viewModel.state == playback.state)
        #expect(viewModel.localizedStateText() == "state:\(String(describing: playback.state))")

        let nextURL = URL(fileURLWithPath: "/library/next.mp3")
        viewModel.applyAssetChanged(nextURL)
        viewModel.applyStateChanged(.playing)
        _ = viewModel.makeMediaView()

        #expect(viewModel.currentURL == nextURL)
        #expect(viewModel.state == .playing)
        #expect(media.makeMediaViewCallCount == 1)

        let emptyViewModel = PlaybackHeroViewModel(playback: nil)
        #expect(emptyViewModel.currentURL == nil)
        #expect(emptyViewModel.state == .idle)
        #expect(emptyViewModel.localizedStateText() == String(describing: PlaybackStatus.idle))
        _ = emptyViewModel.makeMediaView()
    }

    @Test
    func observerForwardsAssetAndStateButStopsAfterCancellation() {
        let playback = PlaybackStub()
        let viewModel = PlaybackHeroViewModel(playback: nil)
        let playbackCapability = HeroPlaybackCapabilityAdapter(playback: playback)
        let observer = PlaybackHeroObserver(
            playback: playbackCapability,
            library: HeroLibraryCapabilityAdapter(library: nil),
            scene: HeroSceneCapabilityAdapter(scene: nil),
            viewModel: viewModel
        )
        let nextURL = URL(fileURLWithPath: "/library/observer.mp3")

        playback.send(.assetChanged(nextURL))
        playback.send(.stateChanged(.playing))
        playback.send(.timeChanged(currentTime: 12, progress: 0.4))
        #expect(viewModel.currentURL == nextURL)
        #expect(viewModel.state == .playing)

        observer.cancel()
        observer.cancel()
        playback.send(.assetChanged(nil))
        playback.send(.stateChanged(.paused))
        #expect(viewModel.currentURL == nextURL)
        #expect(viewModel.state == .playing)
    }

    /// 仓库为空时隐藏 Hero，仓库恢复后 Hero 重新显示。
    ///
    /// 测试场景：音乐场景下，仓库从非空变为空时 Hero 隐藏；仓库恢复后 Hero 重新显示。
    /// 非音乐场景下 Hero 始终隐藏（无论仓库状态）。
    @Test
    func emptyRepositoryHidesHeroAndPopulatedLibraryRestoresIt() {
        let library = AudioLibraryStub()
        let scene = SceneStub(currentScene: .music)
        let playbackStub = PlaybackStub()
        // 能力 Adapter 以 `weak` 持有 Provider，故 Provider 与 Adapter 都需
        // 由测试显式持有：临时 `PlaybackStub()` 会立即释放，使 currentURL 变 nil。
        let playbackCapability = HeroPlaybackCapabilityAdapter(playback: playbackStub)
        let libraryCapability = HeroLibraryCapabilityAdapter(library: library)
        let sceneCapability = HeroSceneCapabilityAdapter(scene: scene)
        let viewModel = PlaybackHeroViewModel(
            playback: playbackCapability,
            isMusicSceneActive: true
        )
        let observer = PlaybackHeroObserver(
            playback: playbackCapability,
            library: libraryCapability,
            scene: sceneCapability,
            viewModel: viewModel
        )

        // 音乐场景 + 有曲目 + 仓库非空 → Hero 可见
        #expect(viewModel.isHeroVisible)

        // 仓库变为空 → Hero 隐藏
        library.send(.repositoryEmpty)
        #expect(!viewModel.isHeroVisible, "Empty music repository should hide the hero")

        // 仓库恢复 → Hero 重新显示
        library.send(.synced(totalCount: 2))
        #expect(viewModel.isHeroVisible)

        // 非确认空的更新事件不应隐藏 Hero
        library.send(.updated(totalCount: 0))
        #expect(viewModel.isHeroVisible, "Only the confirmed-empty domain event should hide the hero")

        // 删除事件需要等待确认空事件
        library.send(.deleted(urls: [URL(fileURLWithPath: "/library/track.mp3")], totalCount: 0))
        #expect(viewModel.isHeroVisible, "A zero-count deletion must wait for the confirmed-empty event")
        library.send(.repositoryEmpty)
        #expect(!viewModel.isHeroVisible)

        // 切到有声书场景 → Hero 始终隐藏（即使仓库恢复）
        scene.setCurrentScene(.audiobooks)
        library.send(.synced(totalCount: 2))
        #expect(!viewModel.isHeroVisible, "Hero must be hidden in audiobooks scene regardless of repository state")

        // 切回音乐场景 → Hero 恢复显示
        scene.setCurrentScene(.music)
        #expect(viewModel.isHeroVisible, "Hero should be visible again in music scene")

        observer.cancel()
        library.send(.updated(totalCount: 1))
        #expect(viewModel.isHeroVisible, "Cancelled observers must not change hero visibility")
    }

    /// 场景切换时 Hero 可见性必须跟随场景：切离音乐场景后 Hero 必须隐藏。
    ///
    /// 回归测试：音乐场景播放歌曲 A → 切换到有声书场景 → Hero 仍显示歌曲 A 的信息。
    /// 原因：`SceneObserver.stop()` 保留 `currentURL` 以便切回时恢复，但 Hero 的
    /// `isHeroVisible` 逻辑没有正确检查场景——非音乐场景时不应显示 Hero。
    @Test
    func switchingAwayFromMusicSceneHidesHero() {
        let playback = PlaybackStub()
        playback.currentURL = URL(fileURLWithPath: "/library/song-a.mp3")
        playback.state = .playing
        let scene = SceneStub(currentScene: .music)
        let library = AudioLibraryStub()

        let playbackCapability = HeroPlaybackCapabilityAdapter(playback: playback)
        let libraryCapability = HeroLibraryCapabilityAdapter(library: library)
        let sceneCapability = HeroSceneCapabilityAdapter(scene: scene)
        let viewModel = PlaybackHeroViewModel(
            playback: playbackCapability,
            isMusicSceneActive: true
        )
        let observer = PlaybackHeroObserver(
            playback: playbackCapability,
            library: libraryCapability,
            scene: sceneCapability,
            viewModel: viewModel
        )

        // 音乐场景 + 有曲目 + 仓库非空 → Hero 可见
        #expect(viewModel.isMusicSceneActive == true)
        #expect(viewModel.currentURL != nil)
        #expect(viewModel.isHeroVisible, "音乐场景播放时应显示 Hero")

        // 切换到有声书场景（模拟 SceneObserver.stop() 保留 currentURL 的情况）
        scene.setCurrentScene(.audiobooks)

        // 关键断言：切离音乐场景后 Hero 必须隐藏，即使 currentURL 仍在
        #expect(viewModel.isMusicSceneActive == false)
        #expect(viewModel.currentURL != nil, "stop() 保留 currentURL 以便恢复")
        #expect(!viewModel.isHeroVisible, "切离音乐场景后 Hero 必须隐藏，不应显示上一场景的曲目信息")

        // 切回音乐场景 → Hero 应恢复显示
        scene.setCurrentScene(.music)
        #expect(viewModel.isMusicSceneActive == true)
        #expect(viewModel.isHeroVisible, "切回音乐场景后 Hero 应恢复显示")

        observer.cancel()
    }

    @Test
    func pluginAssemblesDocsAndPlaybackViewsThenReleasesObserver() async throws {
        let kernel = KernelCoreContainer()
        let docs = DefaultDocsViewProvider()
        try kernel.registerProvider((any DocsViewProviding).self, docs)
        let playback = PlaybackStub()
        let media = MediaStub()
        try kernel.registerProvider((any PlaybackProviding).self, playback)
        try kernel.registerProvider((any PlaybackMediaProviding).self, media)
        let plugin = PlaybackHeroPlugin()

        try plugin.onRegister(kernel: kernel)
        try await plugin.onBootAsync(kernel: kernel)
        try await plugin.onReadyAsync(kernel: kernel)

        #expect(docs.aboutEntries.contains { $0.id == plugin.id })
        #expect(docs.manualEntries.contains { $0.id == plugin.id })
        #expect(plugin.addHeroView() != nil)
        #expect(plugin.addRightAlbumView() != nil)

        try await plugin.onShutdownAsync(kernel: kernel)
        #expect(plugin.addHeroView() == nil)
        #expect(plugin.addRightAlbumView() == nil)
    }

    @Test
    func pluginContributesHeroViewsAfterPlaybackProvidersAreReady() async throws {
        let kernel = KernelCoreContainer()
        let docs = DefaultDocsViewProvider()
        let contributions = PluginContributionService(kernel: kernel)
        try kernel.registerProvider((any DocsViewProviding).self, docs)
        try kernel.registerProvider((any PluginContributionProviding).self, contributions)
        try kernel.registerProvider((any PluginProviding).self, contributions)
        try kernel.registerProvider((any PlaybackProviding).self, PlaybackStub())
        try kernel.registerProvider((any PlaybackMediaProviding).self, MediaStub())
        try kernel.registerProvider((any SceneProviding).self, SceneStub(currentScene: .music))

        let plugin = PlaybackHeroPlugin()
        try await kernel.startAsync(plugins: [plugin])

        #expect(contributions.getHeroView() != nil)
        #expect(contributions.getRightAlbumView() != nil)
        try await kernel.stopAsync()
    }

    // MARK: - Idle placeholder（无当前曲目）

    /// 仓库非空但没有当前曲目时，占位态必须亮起。
    ///
    /// 复现用户报告的启动态空播放器：仓库里有歌、用户还没选，
    /// 空仓库引导不亮、真实封面也没有——控制区顶部整片空白。
    /// 占位态接手这块区域。
    @Test
    func idlePlaceholderShowsWhenLibraryHasTracksButNoTrackIsSelected() {
        let library = AudioLibraryStub()
        library.scanState = .nonEmpty
        let scene = SceneStub(currentScene: .music)
        let playback = PlaybackStub()
        // 无当前曲目：这是本用例的前提。
        playback.currentURL = nil

        let playbackCapability = HeroPlaybackCapabilityAdapter(playback: playback)
        let libraryCapability = HeroLibraryCapabilityAdapter(library: library)
        let sceneCapability = HeroSceneCapabilityAdapter(scene: scene)
        let viewModel = PlaybackHeroViewModel(
            playback: playbackCapability,
            isMusicSceneActive: true
        )
        let observer = PlaybackHeroObserver(
            playback: playbackCapability,
            library: libraryCapability,
            scene: sceneCapability,
            viewModel: viewModel
        )

        #expect(viewModel.isRepositoryKnownNonEmpty)
        #expect(!viewModel.isHeroVisible, "没有当前曲目时不应呈现真实封面")
        #expect(viewModel.showsIdlePlaceholder, "仓库非空且无当前曲目时应呈现占位")

        observer.cancel()
    }

    /// 仓库还没扫过时不得呈现占位。
    ///
    /// 「还没扫过」不是「确认非空」：若此刻就亮占位，启动瞬间会闪一下，
    /// 随后扫描完成再变成别的状态。
    @Test
    func idlePlaceholderStaysHiddenUntilLibraryScanConcludes() {
        let library = AudioLibraryStub()
        // 默认即「还没扫过」。
        #expect(library.scanState == .unknown)
        let scene = SceneStub(currentScene: .music)
        let playback = PlaybackStub()
        playback.currentURL = nil

        let playbackCapability = HeroPlaybackCapabilityAdapter(playback: playback)
        let libraryCapability = HeroLibraryCapabilityAdapter(library: library)
        let sceneCapability = HeroSceneCapabilityAdapter(scene: scene)
        let viewModel = PlaybackHeroViewModel(
            playback: playbackCapability,
            isMusicSceneActive: true
        )
        let observer = PlaybackHeroObserver(
            playback: playbackCapability,
            library: libraryCapability,
            scene: sceneCapability,
            viewModel: viewModel
        )

        #expect(!viewModel.isRepositoryKnownNonEmpty)
        #expect(!viewModel.showsIdlePlaceholder, "扫描结论未知时不得呈现占位")

        // 扫描完成、确认非空 → 占位亮起。
        library.send(.synced(totalCount: 3))
        #expect(viewModel.isRepositoryKnownNonEmpty)
        #expect(viewModel.showsIdlePlaceholder)

        observer.cancel()
    }

    /// 仓库为空时不得呈现占位——那块区域归空仓库引导管。
    @Test
    func idlePlaceholderHiddenWhenLibraryIsEmpty() {
        let library = AudioLibraryStub()
        library.scanState = .empty
        let scene = SceneStub(currentScene: .music)
        let playback = PlaybackStub()
        playback.currentURL = nil

        let playbackCapability = HeroPlaybackCapabilityAdapter(playback: playback)
        let libraryCapability = HeroLibraryCapabilityAdapter(library: library)
        let sceneCapability = HeroSceneCapabilityAdapter(scene: scene)
        let viewModel = PlaybackHeroViewModel(
            playback: playbackCapability,
            isMusicSceneActive: true
        )
        let observer = PlaybackHeroObserver(
            playback: playbackCapability,
            library: libraryCapability,
            scene: sceneCapability,
            viewModel: viewModel
        )

        #expect(viewModel.isRepositoryEmpty)
        #expect(!viewModel.isRepositoryKnownNonEmpty)
        #expect(!viewModel.showsIdlePlaceholder, "仓库为空时不得呈现占位（引导接管该区域）")

        observer.cancel()
    }

    /// 有当前曲目时占位必须让位给真实封面。
    @Test
    func idlePlaceholderYieldsToRealHeroWhenTrackIsSelected() {
        let library = AudioLibraryStub()
        library.scanState = .nonEmpty
        let scene = SceneStub(currentScene: .music)
        let playback = PlaybackStub()
        // 起始状态：尚未选中任何曲目。
        playback.currentURL = nil

        let playbackCapability = HeroPlaybackCapabilityAdapter(playback: playback)
        let libraryCapability = HeroLibraryCapabilityAdapter(library: library)
        let sceneCapability = HeroSceneCapabilityAdapter(scene: scene)
        let viewModel = PlaybackHeroViewModel(
            playback: playbackCapability,
            isMusicSceneActive: true
        )
        let observer = PlaybackHeroObserver(
            playback: playbackCapability,
            library: libraryCapability,
            scene: sceneCapability,
            viewModel: viewModel
        )

        // 尚未选中任何曲目 → 占位。
        #expect(viewModel.showsIdlePlaceholder)

        // 选中曲目 → 真实封面接管，占位退场。
        playback.send(.assetChanged(URL(fileURLWithPath: "/library/picked.mp3")))
        #expect(viewModel.isHeroVisible)
        #expect(!viewModel.showsIdlePlaceholder, "有当前曲目时占位必须让位")

        // 取消选择 → 占位重新接管。
        playback.send(.assetChanged(nil))
        #expect(!viewModel.isHeroVisible)
        #expect(viewModel.showsIdlePlaceholder)

        observer.cancel()
    }

    /// 非音乐场景不得呈现占位。
    @Test
    func idlePlaceholderHiddenOutsideMusicScene() {
        let library = AudioLibraryStub()
        library.scanState = .nonEmpty
        let scene = SceneStub(currentScene: .audiobooks)
        let playback = PlaybackStub()
        playback.currentURL = nil

        let playbackCapability = HeroPlaybackCapabilityAdapter(playback: playback)
        let libraryCapability = HeroLibraryCapabilityAdapter(library: library)
        let sceneCapability = HeroSceneCapabilityAdapter(scene: scene)
        let viewModel = PlaybackHeroViewModel(
            playback: playbackCapability,
            isMusicSceneActive: false
        )
        let observer = PlaybackHeroObserver(
            playback: playbackCapability,
            library: libraryCapability,
            scene: sceneCapability,
            viewModel: viewModel
        )

        #expect(!viewModel.showsIdlePlaceholder, "非音乐场景不得呈现占位")

        observer.cancel()
    }

    /// 失败态在 Hero 内就地暴露文案；恢复后立即消失。
    @Test
    func failedStateExposesInlineFailureText() {
        let playback = PlaybackStub()
        playback.state = .failed(.iCloudDownloadFailed("timed out"))
        let media = MediaStub()
        let playbackCapability = HeroPlaybackCapabilityAdapter(playback: playback)
        let mediaCapability = HeroMediaCapabilityAdapter(media: media)
        let viewModel = PlaybackHeroViewModel(playback: playbackCapability, media: mediaCapability)

        #expect(viewModel.failure == .iCloudDownloadFailed("timed out"))
        #expect(viewModel.failureText == "failure:iCloudDownloadFailed(\"timed out\")")
        #expect(viewModel.retryLabel == "Retry")

        viewModel.applyStateChanged(.playing)
        #expect(viewModel.failure == nil)
        #expect(viewModel.failureText == nil)
    }

    /// 引擎缺席时仍给出可读兜底，失败区不会变成空白。
    @Test
    func failedStateFallsBackWithoutMediaProvider() {
        let playback = PlaybackStub()
        playback.state = .failed(.noAsset)
        let playbackCapability = HeroPlaybackCapabilityAdapter(playback: playback)
        let viewModel = PlaybackHeroViewModel(playback: playbackCapability)

        #expect(viewModel.failureText == String(describing: PlaybackFailure.noAsset))
        #expect(!viewModel.retryLabel.isEmpty)
    }

    /// iCloud 失败的重试走引擎的原请求重放，保留起始位置与自动播放语义。
    @Test
    func retryReplaysICloudFailureThroughEngineRetry() async {
        let playback = PlaybackStub()
        playback.state = .failed(.iCloudDownloadFailed("timed out"))
        let playbackCapability = HeroPlaybackCapabilityAdapter(playback: playback)
        let viewModel = PlaybackHeroViewModel(playback: playbackCapability)

        await viewModel.retry()

        #expect(playback.retriedLoadCount == 1)
        #expect(playback.playedURLs.isEmpty)
    }

    /// 非 iCloud 失败按当前资源重新发起播放。
    @Test
    func retryReplaysCurrentAssetForOtherFailures() async {
        let playback = PlaybackStub()
        let url = URL(fileURLWithPath: "/library/broken.mp3")
        playback.currentURL = url
        playback.state = .failed(.invalidAsset)
        let playbackCapability = HeroPlaybackCapabilityAdapter(playback: playback)
        let viewModel = PlaybackHeroViewModel(playback: playbackCapability)

        await viewModel.retry()

        #expect(playback.retriedLoadCount == 0)
        #expect(playback.playedURLs == [url])
    }

    /// 非失败态的重试是安静的空操作。
    @Test
    func retryIsNoOpOutsideFailedState() async {
        let playback = PlaybackStub()
        playback.state = .paused
        let playbackCapability = HeroPlaybackCapabilityAdapter(playback: playback)
        let viewModel = PlaybackHeroViewModel(playback: playbackCapability)

        await viewModel.retry()

        #expect(playback.retriedLoadCount == 0)
        #expect(playback.playedURLs.isEmpty)
    }
}
