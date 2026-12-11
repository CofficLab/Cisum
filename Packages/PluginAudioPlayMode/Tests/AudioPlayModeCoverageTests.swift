import ProviderScene
import ProviderPlayback
import ProviderAudioLibrary
import Foundation
import MagicKit
import MagicPlayMan
import Testing
@testable import PluginAudioPlayMode

// MARK: - 探针实现

/// 最小排序能力探针：记录顺序/随机重建队列的调用。
@MainActor
private final class OrderingProbe: AudioQueueOrderingCapability {
    var onSort: ((_ currentURL: URL?) async throws -> Void)?
    var onShuffle: ((_ currentURL: URL?) async throws -> Void)?

    func sort(currentURL: URL?) async throws { try await onSort?(currentURL) }
    func shuffle(currentURL: URL?) async throws { try await onShuffle?(currentURL) }
}

/// 最小播放探针：支持广播 playModeChanged 事件。
/// 最小播放探针：同时实现内核 Provider 与本插件的播放模式能力。
@MainActor
private final class PlaybackProbe: PlaybackProviding, AudioPlayModeCapability {
    var state: PlaybackStatus = .idle
    var currentURL: URL?
    var currentTime: TimeInterval = 0
    var duration: TimeInterval = 0
    var progress: Double = 0
    var playMode: PlaybackMode = .sequence
    var likedAssets: Set<URL> = []
    var isPlaying: Bool { false }
    var hasAsset: Bool { currentURL != nil }

    var setModes: [PlaybackMode] = []
    private var observers: [UUID: (PlaybackProvidingEvent) -> Void] = [:]

    func emitPlayModeChanged(_ mode: PlaybackMode) {
        let event = PlaybackProvidingEvent.playModeChanged(mode)
        for observer in observers.values { observer(event) }
    }

    func play(_ url: URL) async {}
    func play(_ url: URL, startTime: TimeInterval?) async {}
    func pause() {}
    func toggle() {}
    func seek(toProgress progress: Double) {}
    func seek(toTime time: TimeInterval) {}
    func next() {}
    func previous() {}
    func setPlayMode(_ mode: PlaybackMode) { setModes.append(mode); playMode = mode }
    func toggleCurrentLike() {}
    func togglePlayMode() {}

    @discardableResult
    func addObserver(
        _ callback: @escaping (PlaybackProvidingEvent) -> Void
    ) -> any PlaybackProvidingObserverHandle {
        let id = UUID()
        observers[id] = callback
        return ProbePlaybackHandle { [weak self] in
            self?.observers.removeValue(forKey: id)
        }
    }

    @discardableResult
    func addObserver(
        _ callback: @escaping (AudioPlayModeEvent) -> Void
    ) -> any AudioPlayModeObserverHandle {
        let id = UUID()
        observers[id] = { event in
            guard case let .playModeChanged(mode) = event else { return }
            callback(.playModeChanged(mode))
        }
        return ProbePlaybackHandle { [weak self] in
            self?.observers.removeValue(forKey: id)
        }
    }
}

@MainActor
private final class ProbePlaybackHandle: PlaybackProvidingObserverHandle, AudioPlayModeObserverHandle {
    private let onCancel: () -> Void
    private var cancelled = false

    init(onCancel: @escaping () -> Void) {
        self.onCancel = onCancel
    }

    func cancel() {
        guard !cancelled else { return }
        cancelled = true
        onCancel()
    }
}

/// 最小场景探针：触发 selectionChanged 事件。
/// 最小场景探针：同时实现内核 Provider 与本插件的场景能力。
@MainActor
private final class SceneProbe: SceneProviding, AudioPlayModeSceneCapability {
    var scenes: [AppScene] = [.music, .audiobooks]
    var currentScene: AppScene?
    private var observers: [UUID: (SceneProvidingEvent) -> Void] = [:]

    func setCurrentScene(_ scene: AppScene) {
        currentScene = scene
        let event = SceneProvidingEvent.selectionChanged(scene: scene)
        for observer in observers.values { observer(event) }
    }

    func restoreCurrentScene() {}

    @discardableResult
    func addObserver(
        _ callback: @escaping (SceneProvidingEvent) -> Void
    ) -> any SceneProvidingObserverHandle {
        let id = UUID()
        observers[id] = callback
        return ProbeSceneHandle { [weak self] in
            self?.observers.removeValue(forKey: id)
        }
    }

    @discardableResult
    func addObserver(
        _ callback: @escaping (AudioPlayModeSceneEvent) -> Void
    ) -> any AudioPlayModeSceneObserverHandle {
        let id = UUID()
        observers[id] = { event in
            guard case let .selectionChanged(scene) = event else { return }
            callback(.selectionChanged(scene: scene))
        }
        return ProbeSceneHandle { [weak self] in
            self?.observers.removeValue(forKey: id)
        }
    }
}

@MainActor
private final class ProbeSceneHandle: SceneProvidingObserverHandle, AudioPlayModeSceneObserverHandle {
    private let onCancel: () -> Void
    private var cancelled = false

    init(onCancel: @escaping () -> Void) {
        self.onCancel = onCancel
    }

    func cancel() {
        guard !cancelled else { return }
        cancelled = true
        onCancel()
    }
}

// MARK: - AudioPlayModeStore

@Suite(.serialized)
struct AudioPlayModeStoreTests {
    @Test
    func resolvedPlayModePrefersLocalValue() {
        #expect(AudioPlayModeStore.resolvedPlayMode(
            localRawValue: PlaybackMode.loop.rawValue,
            cloudRawValue: PlaybackMode.shuffle.rawValue
        ) == .loop)
    }

    @Test
    func resolvedPlayModeFallsBackToCloud() {
        #expect(AudioPlayModeStore.resolvedPlayMode(
            localRawValue: nil,
            cloudRawValue: PlaybackMode.shuffle.rawValue
        ) == .shuffle)
    }

    @Test
    func resolvedPlayModeDefaultsToSequence() {
        #expect(AudioPlayModeStore.resolvedPlayMode(localRawValue: nil, cloudRawValue: nil) == .sequence)
        #expect(AudioPlayModeStore.resolvedPlayMode(
            localRawValue: "bogus",
            cloudRawValue: "also-bogus"
        ) == .sequence)
    }

    @Test
    func storeAndGetRoundTrip() async {
        let store = AudioPlayModeStore.shared
        await store.storePlayMode(.shuffle)
        #expect(await store.getPlayMode() == .shuffle)
    }

    @Test
    func storeRawInvalidValueFallsBack() async {
        let store = AudioPlayModeStore.shared
        await store.storePlayModeRawValue("bogus", shortName: "Bogus")
        #expect(await store.getPlayMode() == .sequence)
    }

    @Test
    func resetRestoresDefault() async {
        let store = AudioPlayModeStore.shared
        await store.storePlayMode(.loop)
        await store.resetToDefault()
        #expect(await store.getPlayMode() == .sequence)
    }

    @Test
    func availableModesExposeSupportedSet() async {
        let store = AudioPlayModeStore.shared
        #expect(await store.getAvailableModes() == [.sequence, .repeatAll, .loop, .shuffle])
        #expect(await store.isModeAvailable(.shuffle))
        #expect(await store.isModeAvailable(.repeatAll))
    }

    // MARK: - 旧键迁移（#144）

    private static let legacyKey = "AudioPluginCurrentPlayMode"

    private func makePreferences(
        localValues: [String: Any] = [:],
        cloudValues: [String: String] = [:]
    ) -> (preferences: PreferenceStore, cloud: InMemoryCloudKeyValueStore) {
        let suiteName = "AudioPlayModeStoreTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        for (key, value) in localValues {
            defaults.set(value, forKey: key)
        }

        let cloud = InMemoryCloudKeyValueStore(initialValues: cloudValues)
        return (PreferenceStore(defaults: defaults, cloud: cloud), cloud)
    }

    @Test
    func legacyPlayModeMigratesFromLocalDefaults() async {
        let (preferences, cloud) = makePreferences(
            localValues: [Self.legacyKey: PlaybackMode.shuffle.rawValue]
        )
        let store = AudioPlayModeStore(preferences: preferences)

        #expect(await store.getPlayMode() == .shuffle)
        #expect(preferences.defaults.string(forKey: "audioPlayMode") == PlaybackMode.shuffle.rawValue)
        #expect(cloud.string(forKey: "audioPlayMode") == PlaybackMode.shuffle.rawValue)
        #expect(preferences.defaults.string(forKey: Self.legacyKey) == nil)
        #expect(cloud.string(forKey: Self.legacyKey) == nil)
    }

    @Test
    func legacyPlayModeMigratesFromCloudWhenLocalIsEmpty() async {
        let (preferences, _) = makePreferences(
            cloudValues: [Self.legacyKey: PlaybackMode.loop.rawValue]
        )
        let store = AudioPlayModeStore(preferences: preferences)

        #expect(await store.getPlayMode() == .loop)
        #expect(preferences.defaults.string(forKey: "audioPlayMode") == PlaybackMode.loop.rawValue)
        #expect(preferences.defaults.string(forKey: Self.legacyKey) == nil)
    }

    @Test
    func currentPlayModeIsNotOverwrittenByLegacyValue() async {
        let (preferences, _) = makePreferences(
            localValues: [Self.legacyKey: PlaybackMode.shuffle.rawValue],
            cloudValues: ["audioPlayMode": PlaybackMode.repeatAll.rawValue]
        )
        let store = AudioPlayModeStore(preferences: preferences)

        #expect(await store.getPlayMode() == .repeatAll)
        #expect(preferences.defaults.string(forKey: "audioPlayMode") == nil)
    }

    @Test
    func unparsableLegacyPlayModeIsClearedWithoutWritingNewKey() async {
        let (preferences, cloud) = makePreferences(
            localValues: [Self.legacyKey: "bogus"]
        )
        let store = AudioPlayModeStore(preferences: preferences)

        #expect(await store.getPlayMode() == .sequence)
        #expect(preferences.defaults.string(forKey: "audioPlayMode") == nil)
        #expect(preferences.defaults.string(forKey: Self.legacyKey) == nil)
        #expect(cloud.string(forKey: Self.legacyKey) == nil)
    }
}

// MARK: - AudioPlayModeViewModel

@MainActor
struct AudioPlayModeViewModelTests {
    private func makeViewModel(
        targetScene: AppScene = .music,
        capability: PlaybackProbe? = PlaybackProbe(),
        onSort: @escaping (_ currentURL: URL?) async throws -> Void = { _ in },
        onShuffle: @escaping (_ currentURL: URL?) async throws -> Void = { _ in },
        load: @escaping AudioPlayModeLoadAction = { .sequence },
        store: @escaping AudioPlayModeStoreAction = { _, _ in }
    ) -> AudioPlayModeViewModel {
        let ordering = OrderingProbe()
        ordering.onSort = onSort
        ordering.onShuffle = onShuffle
        return AudioPlayModeViewModel(
            targetScene: targetScene,
            playback: capability,
            ordering: ordering,
            loadPlayMode: load,
            storePlayMode: store
        )
    }

    @Test
    func sceneChangeToTargetActivatesAndRestoresMode() async throws {
        let capability = PlaybackProbe()
        capability.playMode = .sequence
        let viewModel = makeViewModel(capability: capability, load: { .loop })

        viewModel.handleSceneChange(.music)
        try await Task.sleep(for: .milliseconds(100))

        #expect(capability.setModes == [.loop])
    }

    @Test
    func sceneChangeToOtherSceneDeactivates() async throws {
        let capability = PlaybackProbe()
        let viewModel = makeViewModel(capability: capability, load: { .loop })

        viewModel.handleSceneChange(.audiobooks)
        try await Task.sleep(for: .milliseconds(100))
        #expect(capability.setModes.isEmpty)

        // 回到目标场景重新激活。
        viewModel.handleSceneChange(.music)
        try await Task.sleep(for: .milliseconds(100))
        #expect(capability.setModes == [.loop])
    }

    @Test
    func activateSkipsWhenStoredModeMatchesCurrent() async throws {
        let capability = PlaybackProbe()
        capability.playMode = .loop
        let viewModel = makeViewModel(capability: capability, load: { .loop })

        viewModel.handleSceneChange(.music)
        try await Task.sleep(for: .milliseconds(100))

        #expect(capability.setModes.isEmpty)
    }

    @Test
    func playModeChangedToSequenceSortsQueue() async throws {
        let capability = PlaybackProbe()
        capability.playMode = .sequence
        capability.currentURL = URL(fileURLWithPath: "/tmp/a.mp3")
        var sortedURL: URL?
        var stored: [String] = []
        let viewModel = makeViewModel(
            capability: capability,
            onSort: { sortedURL = $0 },
            store: { raw, _ in stored.append(raw) }
        )

        viewModel.handleSceneChange(.music)
        try await Task.sleep(for: .milliseconds(100))
        viewModel.applyPlayModeChanged(.sequence)
        try await Task.sleep(for: .milliseconds(200))

        #expect(sortedURL == capability.currentURL)
        #expect(stored == [PlaybackMode.sequence.rawValue])
    }

    @Test
    func playModeChangedToShuffleShufflesQueue() async throws {
        let capability = PlaybackProbe()
        capability.playMode = .sequence
        var shuffledURL: URL?
        let viewModel = makeViewModel(
            capability: capability,
            onShuffle: { shuffledURL = $0 },
            store: { _, _ in }
        )

        viewModel.handleSceneChange(.music)
        try await Task.sleep(for: .milliseconds(100))
        viewModel.applyPlayModeChanged(.shuffle)
        try await Task.sleep(for: .milliseconds(200))

        #expect(shuffledURL == capability.currentURL)
    }

    @Test
    func playModeChangedToLoopOnlyStores() async throws {
        let capability = PlaybackProbe()
        capability.playMode = .sequence
        var sorted = false
        var shuffled = false
        var stored: [String] = []
        let viewModel = makeViewModel(
            capability: capability,
            onSort: { _ in sorted = true },
            onShuffle: { _ in shuffled = true },
            store: { raw, _ in stored.append(raw) }
        )

        viewModel.handleSceneChange(.music)
        try await Task.sleep(for: .milliseconds(100))
        viewModel.applyPlayModeChanged(.loop)
        try await Task.sleep(for: .milliseconds(200))

        #expect(!sorted)
        #expect(!shuffled)
        #expect(stored == [PlaybackMode.loop.rawValue])
    }

    @Test
    func playModeChangedWhenInactiveIsIgnored() async throws {
        let capability = PlaybackProbe()
        var sorted = false
        let viewModel = makeViewModel(capability: capability, onSort: { _ in sorted = true })

        viewModel.applyPlayModeChanged(.sequence)
        try await Task.sleep(for: .milliseconds(200))
        #expect(!sorted)
    }

    @Test
    func sortErrorIsHandledGracefully() async throws {
        let capability = PlaybackProbe()
        capability.playMode = .sequence
        let viewModel = makeViewModel(
            capability: capability,
            onSort: { _ in throw PlayModeTestError.boom },
            store: { _, _ in }
        )

        viewModel.handleSceneChange(.music)
        try await Task.sleep(for: .milliseconds(100))
        viewModel.applyPlayModeChanged(.sequence)
        try await Task.sleep(for: .milliseconds(200))
        // 不崩溃即为通过；错误路径记录日志并弹出提示。
        #expect(capability.playMode == .sequence)
    }
}

private enum PlayModeTestError: Error {
    case boom
}

// MARK: - AudioPlayModeObserver

@MainActor
struct AudioPlayModeObserverTests {
    @Test
    func sceneEventsDriveViewModelActivation() async throws {
        let scene = SceneProbe()
        scene.currentScene = .music
        let playback = PlaybackProbe()
        playback.playMode = .sequence
        let capability = PlaybackProbe()

        let viewModel = AudioPlayModeViewModel(
            targetScene: .music,
            playback: capability,
            ordering: OrderingProbe(),
            loadPlayMode: { .shuffle },
            storePlayMode: { _, _ in }
        )
        let observer = AudioPlayModeObserver(scene: scene, playback: playback, viewModel: viewModel)
        defer { observer.cancel() }

        scene.setCurrentScene(.audiobooks)
        try await Task.sleep(for: .milliseconds(50))
        #expect(capability.setModes.isEmpty)

        scene.setCurrentScene(.music)
        try await Task.sleep(for: .milliseconds(100))
        #expect(capability.setModes == [.shuffle])
    }

    @Test
    func playbackModeEventsApplyToViewModel() async throws {
        let scene = SceneProbe()
        let playback = PlaybackProbe()
        let capability = PlaybackProbe()
        capability.playMode = .sequence
        var stored: [String] = []
        let viewModel = AudioPlayModeViewModel(
            targetScene: .music,
            playback: capability,
            ordering: OrderingProbe(),
            loadPlayMode: { .sequence },
            storePlayMode: { raw, _ in stored.append(raw) }
        )
        let observer = AudioPlayModeObserver(scene: scene, playback: playback, viewModel: viewModel)
        defer { observer.cancel() }

        // 先激活，再触发外部 playMode 变化。
        scene.setCurrentScene(.music)
        try await Task.sleep(for: .milliseconds(100))
        playback.emitPlayModeChanged(.loop)
        try await Task.sleep(for: .milliseconds(200))

        #expect(stored == [PlaybackMode.loop.rawValue])
    }

    @Test
    func cancellingObserverStopsUpdates() async throws {
        let scene = SceneProbe()
        let playback = PlaybackProbe()
        let capability = PlaybackProbe()
        let viewModel = AudioPlayModeViewModel(
            targetScene: .music,
            playback: capability,
            ordering: OrderingProbe(),
            loadPlayMode: { .shuffle },
            storePlayMode: { _, _ in }
        )
        let observer = AudioPlayModeObserver(scene: scene, playback: playback, viewModel: viewModel)

        observer.cancel()
        scene.setCurrentScene(.music)
        try await Task.sleep(for: .milliseconds(100))
        #expect(capability.setModes.isEmpty)
    }
}

// MARK: - 保存 / 队列重建顺序竞态

/// 每次调用都挂起，直到测试显式放行；用于确定性地复现「旧操作后落地」。
@MainActor
private final class ModeOperationGate {
    private(set) var started: [String] = []
    private(set) var completed: [String] = []
    private var gates: [String: CheckedContinuation<Void, Never>] = [:]
    private var released: Set<String> = []

    func pass(_ key: String) async {
        started.append(key)
        if !released.contains(key) {
            await withCheckedContinuation { gates[key] = $0 }
        }
        completed.append(key)
    }

    /// 放行某个操作；若它尚未启动，则启动后立即放行。
    func release(_ key: String) {
        released.insert(key)
        gates[key]?.resume()
        gates[key] = nil
    }
}

@MainActor
struct AudioPlayModeIntentOrderTests {

    @Test
    func supersededPlayModeStoreNeverBecomesTheFinalValue() async throws {
        let capability = PlaybackProbe()
        capability.playMode = .sequence
        let store = ModeOperationGate()
        let viewModel = AudioPlayModeViewModel(
            targetScene: .music,
            playback: capability,
            ordering: OrderingProbe(),
            loadPlayMode: { .sequence },
            storePlayMode: { rawValue, _ in await store.pass(rawValue) }
        )

        viewModel.handleSceneChange(.music)
        try await Task.sleep(for: .milliseconds(100))

        capability.playMode = .shuffle
        viewModel.applyPlayModeChanged(.shuffle)
        await DeterministicWait.expect("shuffle 保存应已启动", timeout: 2.0) {
            store.started.contains(PlaybackMode.shuffle.rawValue)
        }

        capability.playMode = .sequence
        viewModel.applyPlayModeChanged(.sequence)
        try await Task.sleep(for: .milliseconds(100))

        // 故意先放行较新的 sequence：没有串行化时，旧的 shuffle 会最后落地。
        store.release(PlaybackMode.sequence.rawValue)
        store.release(PlaybackMode.shuffle.rawValue)

        await DeterministicWait.expect("两次保存都应完成", timeout: 2.0) {
            store.completed.count == 2
        }
        #expect(store.completed == [PlaybackMode.shuffle.rawValue, PlaybackMode.sequence.rawValue])
    }

    @Test
    func supersededQueueReorderNeverAppliesAfterTheNewerMode() async throws {
        let capability = PlaybackProbe()
        capability.playMode = .sequence
        let ordering = ModeOperationGate()
        let orderingProbe = OrderingProbe()
        orderingProbe.onSort = { _ in await ordering.pass("sort") }
        orderingProbe.onShuffle = { _ in await ordering.pass("shuffle") }

        let viewModel = AudioPlayModeViewModel(
            targetScene: .music,
            playback: capability,
            ordering: orderingProbe,
            loadPlayMode: { .sequence },
            storePlayMode: { _, _ in }
        )

        viewModel.handleSceneChange(.music)
        try await Task.sleep(for: .milliseconds(100))

        capability.playMode = .shuffle
        viewModel.applyPlayModeChanged(.shuffle)
        await DeterministicWait.expect("shuffle 队列重建应已启动", timeout: 2.0) {
            ordering.started.contains("shuffle")
        }

        capability.playMode = .sequence
        viewModel.applyPlayModeChanged(.sequence)
        try await Task.sleep(for: .milliseconds(100))

        // 故意先放行较新的 sort：没有串行化时，旧的 shuffle 会最后生效。
        ordering.release("sort")
        ordering.release("shuffle")

        await DeterministicWait.expect("sort 队列重建应完成", timeout: 2.0) {
            ordering.completed.contains("sort")
        }
        #expect(ordering.completed.last == "sort")
    }
}

// MARK: - AudioQueueOrderingCapabilityAdapter

@MainActor
struct AudioQueueOrderingCapabilityAdapterTests {
    @MainActor
    private final class OrderingProviderProbe: AudioLibraryOrderingProviding {
        var sortURLs: [URL?] = []
        var shuffleURLs: [URL?] = []

        func sort(url: URL?, reason: String) async { sortURLs.append(url) }

        func sortRandom(url: URL?, reason: String, verbose: Bool) async throws {
            shuffleURLs.append(url)
        }
    }

    @Test
    func providerResolvedLazilyOnEachCall() async throws {
        let provider = OrderingProviderProbe()

        // Provider 在装配时尚未注册：适配器必须等调用时再解析。
        let adapter = AudioQueueOrderingCapabilityAdapter(resolveOrdering: { provider })

        let url = URL(fileURLWithPath: "/tmp/lazy-ordering.mp3")
        try await adapter.sort(currentURL: url)
        try await adapter.shuffle(currentURL: url)

        #expect(provider.sortURLs == [url])
        #expect(provider.shuffleURLs == [url])
    }

    @Test
    func missingProviderThrowsUnavailable() async {
        let adapter = AudioQueueOrderingCapabilityAdapter(resolveOrdering: { nil })

        await #expect(throws: AudioLibraryProvidingError.self) {
            try await adapter.sort(currentURL: nil)
        }
        await #expect(throws: AudioLibraryProvidingError.self) {
            try await adapter.shuffle(currentURL: nil)
        }
    }
}
