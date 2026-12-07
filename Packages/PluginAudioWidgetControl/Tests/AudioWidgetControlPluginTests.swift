import MagicKit
import Foundation
import ProviderPlayback
import Testing
@testable import PluginAudioWidgetControl

@Test func pluginMetadataIsStable() {
    #expect(AudioWidgetControlPluginInfo.iconName == "command")
    #expect(!AudioWidgetControlPluginInfo.title.isEmpty)
    #expect(!AudioWidgetControlPluginInfo.description.isEmpty)
}

@Test func navigationResultOnlyAppliesToUnchangedCurrentAsset() {
    let requested = URL(fileURLWithPath: "/tmp/requested.mp3")
    let switched = URL(fileURLWithPath: "/tmp/switched.mp3")

    #expect(AudioWidgetPlaybackRequestPolicy.shouldApplyNavigationResult(
        requestedAsset: requested,
        currentAsset: requested
    ))
    #expect(!AudioWidgetPlaybackRequestPolicy.shouldApplyNavigationResult(
        requestedAsset: requested,
        currentAsset: switched
    ))
    #expect(!AudioWidgetPlaybackRequestPolicy.shouldApplyNavigationResult(
        requestedAsset: requested,
        currentAsset: nil
    ))
}

@Test func navigationResultAppliesToSymlinkedCurrentAsset() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
    let realFile = root.appendingPathComponent("real.mp3")
    let linkedFile = root.appendingPathComponent("linked.mp3")
    defer {
        try? FileManager.default.removeItem(at: root)
    }

    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    try Data("audio".utf8).write(to: realFile)
    try FileManager.default.createSymbolicLink(at: linkedFile, withDestinationURL: realFile)

    #expect(AudioWidgetPlaybackRequestPolicy.shouldApplyNavigationResult(
        requestedAsset: linkedFile,
        currentAsset: realFile
    ))
}

@Test func navigationResultDoesNotApplyToDistinctDanglingSymlinks() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
    let missingTrack = root.appendingPathComponent("missing.mp3")
    let firstLink = root.appendingPathComponent("first.mp3")
    let secondLink = root.appendingPathComponent("second.mp3")
    defer {
        try? FileManager.default.removeItem(at: root)
    }

    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    try FileManager.default.createSymbolicLink(at: firstLink, withDestinationURL: missingTrack)
    try FileManager.default.createSymbolicLink(at: secondLink, withDestinationURL: missingTrack)

    #expect(!AudioWidgetPlaybackRequestPolicy.shouldApplyNavigationResult(
        requestedAsset: firstLink,
        currentAsset: secondLink
    ))
}

@Test func widgetNavigationWaitsForPreviousNavigationTask() {
    #expect(AudioWidgetPlaybackRequestPolicy.shouldWaitForPreviousNavigation(hasPreviousTask: true))
    #expect(!AudioWidgetPlaybackRequestPolicy.shouldWaitForPreviousNavigation(hasPreviousTask: false))
}

@Test func widgetCommandCountPreservesRapidRepeatedCommands() {
    #expect(AudioWidgetPlaybackRequestPolicy.commandCount(from: 3) == 3)
    #expect(AudioWidgetPlaybackRequestPolicy.commandCount(from: NSNumber(value: 3)) == 3)
    #expect(AudioWidgetPlaybackRequestPolicy.commandCount(from: 0) == 0)
    #expect(AudioWidgetPlaybackRequestPolicy.commandCount(from: -2) == 0)
    #expect(AudioWidgetPlaybackRequestPolicy.commandCount(from: 99) == 10)
}

@Test func widgetCommandCountAcceptsLegacyTimestampTrigger() {
    #expect(AudioWidgetPlaybackRequestPolicy.commandCount(from: TimeInterval(1_700_000_000)) == 1)
    #expect(AudioWidgetPlaybackRequestPolicy.commandCount(from: NSNumber(value: 1_700_000_000.0)) == 1)
    #expect(AudioWidgetPlaybackRequestPolicy.commandCount(from: nil) == 0)
    #expect(AudioWidgetPlaybackRequestPolicy.commandCount(from: "unexpected") == 0)
}

@Test func widgetCommandConsumptionPreservesCommandsAddedDuringHandling() {
    #expect(AudioWidgetPlaybackRequestPolicy.remainingCommandCount(
        afterConsuming: 1,
        storedValue: NSNumber(value: 1)
    ) == 0)
    #expect(AudioWidgetPlaybackRequestPolicy.remainingCommandCount(
        afterConsuming: 1,
        storedValue: NSNumber(value: 2)
    ) == 1)
    #expect(AudioWidgetPlaybackRequestPolicy.remainingCommandCount(
        afterConsuming: 3,
        storedValue: NSNumber(value: 2)
    ) == 0)
}

@Test func widgetPlayPauseCommandTogglesOnlyOddRepeatedCommands() {
    #expect(AudioWidgetPlaybackRequestPolicy.playPauseAction(
        currentState: .playing,
        commandCount: 1
    ) == .pause)
    #expect(AudioWidgetPlaybackRequestPolicy.playPauseAction(
        currentState: .paused,
        commandCount: 1
    ) == .play)
    #expect(AudioWidgetPlaybackRequestPolicy.playPauseAction(
        currentState: .playing,
        commandCount: 2
    ) == nil)
    #expect(AudioWidgetPlaybackRequestPolicy.playPauseAction(
        currentState: .paused,
        commandCount: 4
    ) == nil)
}

// MARK: - ViewModel 命令处理

@MainActor
private final class WidgetPlaybackProbe: WidgetPlaybackCapability {
    var state: PlaybackStatus = .idle
    var currentURL: URL?
    var playMode: PlaybackMode = .sequence
    var toggleCount = 0
    var pauseCount = 0
    var playedURLs: [URL] = []

    private var observers: [(WidgetPlaybackEvent) -> Void] = []

    func play(_ url: URL) async { playedURLs.append(url); currentURL = url }
    func pause() { pauseCount += 1 }
    func toggle() { toggleCount += 1 }

    @discardableResult
    func addObserver(
        _ callback: @escaping (WidgetPlaybackEvent) -> Void
    ) -> any WidgetPlaybackObserverHandle {
        observers.append(callback)
        return WidgetPlaybackProbeHandle { [weak self] in
            self?.observers.removeAll()
        }
    }

    func emit(_ event: WidgetPlaybackEvent) {
        observers.forEach { $0(event) }
    }
}

@MainActor
private final class WidgetPlaybackProbeHandle: WidgetPlaybackObserverHandle {
    private var cancelAction: (() -> Void)?

    init(cancelAction: @escaping () -> Void) {
        self.cancelAction = cancelAction
    }

    func cancel() {
        cancelAction?()
        cancelAction = nil
    }
}

@MainActor
private final class WidgetNavigationProbe: WidgetNavigationCapability {
    var nextResult: URL?
    var previousResult: URL?
    var firstResult: URL?
    var lastResult: URL?

    func nextURL(after current: URL) async throws -> URL? { nextResult }
    func previousURL(before current: URL) async throws -> URL? { previousResult }
    func firstURL() async throws -> URL? { firstResult }
    func lastURL() async throws -> URL? { lastResult }
}

@MainActor
struct AudioWidgetControlViewModelTests {
    @Test
    func playPauseOddCommandToggles() {
        let playback = WidgetPlaybackProbe()
        let defaults = UserDefaults(suiteName: AudioWidgetCommandStore.suiteName)!
        defaults.removeObject(forKey: "widgetPlayPauseTrigger")
        defaults.set(3, forKey: "widgetPlayPauseTrigger")

        let viewModel = AudioWidgetControlViewModel(playback: playback)
        viewModel.handleWidgetCommands()

        #expect(playback.toggleCount == 1)
        #expect(defaults.object(forKey: "widgetPlayPauseTrigger") == nil)
    }

    @Test
    func playPauseEvenCommandIsNoOp() {
        let playback = WidgetPlaybackProbe()
        let defaults = UserDefaults(suiteName: AudioWidgetCommandStore.suiteName)!
        defaults.removeObject(forKey: "widgetPlayPauseTrigger")
        defaults.set(4, forKey: "widgetPlayPauseTrigger")

        let viewModel = AudioWidgetControlViewModel(playback: playback)
        viewModel.handleWidgetCommands()

        // 偶数次点击互相抵消：不触发任何动作，但命令仍被消费。
        #expect(playback.pauseCount == 0)
        #expect(playback.toggleCount == 0)
        #expect(defaults.object(forKey: "widgetPlayPauseTrigger") == nil)
    }

    @Test
    func nextCommandNavigatesToAdjacentAsset() async throws {
        let playback = WidgetPlaybackProbe()
        let current = URL(fileURLWithPath: "/tmp/current.mp3")
        let next = URL(fileURLWithPath: "/tmp/next.mp3")
        playback.currentURL = current

        let defaults = UserDefaults(suiteName: AudioWidgetCommandStore.suiteName)!
        defaults.removeObject(forKey: "widgetNextTrigger")
        defaults.set(1, forKey: "widgetNextTrigger")

        let navigation = WidgetNavigationProbe()
        navigation.nextResult = next
        let viewModel = AudioWidgetControlViewModel(playback: playback, navigation: navigation)
        viewModel.handleWidgetCommands()

        // 等待导航任务完成。
        await DeterministicWait.expect(
            "playback.playedURLs 应非空",
            timeout: 2.0
        ) { !playback.playedURLs.isEmpty }
        #expect(playback.playedURLs == [next])
    }

    @Test
    func previousCommandFallsBackToLastAssetInRepeatAll() async throws {
        let playback = WidgetPlaybackProbe()
        let current = URL(fileURLWithPath: "/tmp/current.mp3")
        let last = URL(fileURLWithPath: "/tmp/last.mp3")
        playback.currentURL = current
        playback.playMode = .repeatAll

        let defaults = UserDefaults(suiteName: AudioWidgetCommandStore.suiteName)!
        defaults.removeObject(forKey: "widgetPreviousTrigger")
        defaults.set(1, forKey: "widgetPreviousTrigger")

        let navigation = WidgetNavigationProbe()
        navigation.lastResult = last
        let viewModel = AudioWidgetControlViewModel(playback: playback, navigation: navigation)
        viewModel.handleWidgetCommands()

        await DeterministicWait.expect(
            "playback.playedURLs 应非空",
            timeout: 2.0
        ) { !playback.playedURLs.isEmpty }
        #expect(playback.playedURLs == [last])
    }

    @Test
    func missingCapabilityStillConsumesCommand() {
        let defaults = UserDefaults(suiteName: AudioWidgetCommandStore.suiteName)!
        defaults.removeObject(forKey: "widgetPlayPauseTrigger")
        defaults.set(5, forKey: "widgetPlayPauseTrigger")

        let viewModel = AudioWidgetControlViewModel(playback: nil)
        viewModel.handleWidgetCommands()

        #expect(defaults.object(forKey: "widgetPlayPauseTrigger") == nil)
    }
}

// MARK: - Widget 数据同步

/// `.disabled` 会被内核在注册前过滤掉：命令监听与数据同步必须常驻。
@Test @MainActor func widgetBridgePluginStaysAlwaysOn() {
    #expect(AudioWidgetControlPlugin.shared.metadata.policy.rawValue == "alwaysOn")
}

private final class WidgetDataRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [(title: String, artist: String, isPlaying: Bool, coverArt: Data?)] = []

    var entries: [(title: String, artist: String, isPlaying: Bool, coverArt: Data?)] {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }

    func record(title: String, artist: String, isPlaying: Bool, coverArt: Data?) {
        lock.lock()
        defer { lock.unlock() }
        storage.append((title, artist, isPlaying, coverArt))
    }
}

@MainActor
private func makeSync(
    playback: WidgetPlaybackProbe,
    recorder: WidgetDataRecorder,
    loadCoverArt: @escaping @Sendable (URL) async -> Data? = { _ in Data("cover".utf8) }
) -> AudioWidgetPlaybackSync {
    AudioWidgetPlaybackSync(
        playback: playback,
        saveWidgetData: { title, artist, isPlaying, coverArt in
            recorder.record(title: title, artist: artist, isPlaying: isPlaying, coverArt: coverArt)
        },
        loadCoverArt: loadCoverArt
    )
}

@Test @MainActor func assetChangeWritesWidgetData() async throws {
    let playback = WidgetPlaybackProbe()
    let recorder = WidgetDataRecorder()
    let sync = makeSync(playback: playback, recorder: recorder)
    defer { sync.cancel() }

    let url = URL(fileURLWithPath: "/tmp/track.mp3")
    playback.currentURL = url
    playback.state = .playing
    playback.emit(.assetChanged(url: url))

    await DeterministicWait.expect("Widget 数据应写入", timeout: 2.0) { !recorder.entries.isEmpty }
    let entry = try #require(recorder.entries.first)
    #expect(entry.title == "track")
    #expect(entry.artist == "Cisum")
    #expect(entry.isPlaying)
    #expect(entry.coverArt == Data("cover".utf8))
}

@Test @MainActor func stateChangeWritesPlayingStateOfCurrentAsset() async {
    let playback = WidgetPlaybackProbe()
    let recorder = WidgetDataRecorder()
    let sync = makeSync(playback: playback, recorder: recorder)
    defer { sync.cancel() }

    let url = URL(fileURLWithPath: "/tmp/track.mp3")
    playback.currentURL = url
    playback.state = .paused
    playback.emit(.stateChanged(.paused))

    await DeterministicWait.expect("Widget 数据应写入", timeout: 2.0) { !recorder.entries.isEmpty }
    #expect(recorder.entries.first?.isPlaying == false)
}

@Test @MainActor func clearingAssetWritesIdleWidgetData() {
    let playback = WidgetPlaybackProbe()
    let recorder = WidgetDataRecorder()
    let sync = makeSync(playback: playback, recorder: recorder)
    defer { sync.cancel() }

    playback.currentURL = nil
    playback.emit(.assetChanged(url: nil))

    #expect(recorder.entries.count == 1)
    #expect(recorder.entries.first?.title == "Not Playing")
    #expect(recorder.entries.first?.isPlaying == false)
    #expect(recorder.entries.first?.coverArt == nil)
}

@Test @MainActor func coverArtOfReplacedAssetIsDropped() async {
    let playback = WidgetPlaybackProbe()
    let recorder = WidgetDataRecorder()
    let sync = makeSync(playback: playback, recorder: recorder) { _ in
        try? await Task.sleep(for: .milliseconds(20))
        return Data("cover".utf8)
    }
    defer { sync.cancel() }

    let first = URL(fileURLWithPath: "/tmp/first.mp3")
    let second = URL(fileURLWithPath: "/tmp/second.mp3")
    playback.currentURL = first
    playback.emit(.assetChanged(url: first))
    playback.currentURL = second
    playback.emit(.assetChanged(url: second))

    await DeterministicWait.expect("新曲目应写入", timeout: 2.0) { !recorder.entries.isEmpty }
    #expect(recorder.entries.map(\.title) == ["second"])
}

@Test @MainActor func syncCurrentStateWritesRestoredAsset() async {
    let playback = WidgetPlaybackProbe()
    let recorder = WidgetDataRecorder()
    let sync = makeSync(playback: playback, recorder: recorder)
    defer { sync.cancel() }

    playback.currentURL = URL(fileURLWithPath: "/tmp/restored.mp3")
    playback.state = .paused
    sync.syncCurrentState()

    await DeterministicWait.expect("Widget 数据应写入", timeout: 2.0) { !recorder.entries.isEmpty }
    #expect(recorder.entries.first?.title == "restored")
}

@Test func widgetDataHostForwardsToConfiguredHandler() {
    let recorder = WidgetDataRecorder()
    AudioWidgetDataHost.configure(saveWidgetData: { title, artist, isPlaying, coverArt in
        recorder.record(title: title, artist: artist, isPlaying: isPlaying, coverArt: coverArt)
    })

    AudioWidgetDataHost.saveWidgetData(title: "T", artist: "A", isPlaying: true, coverArt: nil)

    #expect(recorder.entries.count == 1)
    #expect(recorder.entries.first?.title == "T")
    #expect(recorder.entries.first?.artist == "A")
    #expect(recorder.entries.first?.isPlaying == true)
}

@Test func widgetSyncPolicyDropsCoverArtForReplacedAsset() {
    let requested = URL(fileURLWithPath: "/tmp/requested.mp3")
    #expect(AudioWidgetSyncPolicy.shouldApply(requestedAsset: requested, currentAsset: requested))
    #expect(!AudioWidgetSyncPolicy.shouldApply(requestedAsset: requested, currentAsset: nil))
    #expect(!AudioWidgetSyncPolicy.shouldApply(
        requestedAsset: requested,
        currentAsset: URL(fileURLWithPath: "/tmp/other.mp3")
    ))
}
