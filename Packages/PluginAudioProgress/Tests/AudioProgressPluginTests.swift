import Foundation
import MagicKit
import ProviderPlayback
import ProviderScene
import MagicPlayMan
import Testing
@testable import PluginAudioProgress

@Test func audioProgressInfoExportsMetadata() {
    #expect(AudioProgressPluginInfo.titleKey == "Audio Progress")
}

@Test func leavingAudioScenePersistsProgress() {
    #expect(AudioProgressPersistencePolicy.shouldPersistWhenSceneChanges(
        from: "audio",
        to: "book",
        audioSceneName: "audio"
    ))
}

@Test func enteringAudioSceneDoesNotPersistStaleProgress() {
    #expect(!AudioProgressPersistencePolicy.shouldPersistWhenSceneChanges(
        from: "book",
        to: "audio",
        audioSceneName: "audio"
    ))
}

@Test func stayingInAudioSceneDoesNotDuplicateProgressSave() {
    #expect(!AudioProgressPersistencePolicy.shouldPersistWhenSceneChanges(
        from: "audio",
        to: "audio",
        audioSceneName: "audio"
    ))
}

@Test func clearingCurrentAudioURLPersistsNilCurrentAudio() {
    let stored = URL(fileURLWithPath: "/tmp/audio/track.mp3")

    #expect(AudioProgressPersistencePolicy.currentURLToStore(
        nil,
        storedURL: stored,
        supportedExtensions: ["mp3"]
    ) == nil)
}

@Test func supportedCurrentAudioURLPersistsCurrentAudio() {
    let stored = URL(fileURLWithPath: "/tmp/audio/track-01.mp3")
    let current = URL(fileURLWithPath: "/tmp/audio/track-02.FLAC")

    #expect(AudioProgressPersistencePolicy.currentURLToStore(
        current,
        storedURL: stored,
        supportedExtensions: ["mp3", "flac"]
    ) == current)
}

@Test func unsupportedCurrentURLKeepsPreviousAudio() {
    let stored = URL(fileURLWithPath: "/tmp/audio/track.mp3")
    let video = URL(fileURLWithPath: "/tmp/video/movie.mp4")

    #expect(AudioProgressPersistencePolicy.currentURLToStore(
        video,
        storedURL: stored,
        supportedExtensions: ["mp3"]
    ) == stored)
}

@Test func emptyCloudAudioURLIsIgnored() {
    #expect(AudioStateRepo.storedURL(from: "") == nil)
    #expect(AudioStateRepo.storedURL(from: nil) == nil)
    #expect(AudioStateRepo.storedURL(from: "file:///tmp/audio/track.mp3") == URL(fileURLWithPath: "/tmp/audio/track.mp3"))
    #expect(AudioStateRepo.storedURL(from: "  file:///tmp/audio/spaced.mp3\n") == URL(fileURLWithPath: "/tmp/audio/spaced.mp3"))
    #expect(AudioStateRepo.storedURL(from: "/tmp/audio/legacy-track.mp3") == URL(fileURLWithPath: "/tmp/audio/legacy-track.mp3"))
    #expect(AudioStateRepo.storedURL(from: "\t/tmp/audio/legacy-spaced.mp3 ") == URL(fileURLWithPath: "/tmp/audio/legacy-spaced.mp3"))
    #expect(AudioStateRepo.storedURL(from: "not a url") == nil)
}

@Test func localZeroAudioTimeOverridesStaleCloudTime() {
    #expect(AudioStateRepo.storedTime(
        localObject: 0.0,
        localDouble: 0,
        cloudString: "42"
    ) == 0)
    #expect(AudioStateRepo.storedTime(
        localObject: nil,
        localDouble: 0,
        cloudString: "42"
    ) == 42)
    #expect(AudioStateRepo.storedTime(
        localObject: nil,
        localDouble: 0,
        cloudString: "not a time"
    ) == nil)
}

@Test func invalidLocalAudioTimesFallBackToCloud() {
    #expect(AudioStateRepo.storedTime(
        localObject: Double.nan,
        localDouble: .nan,
        cloudString: "42"
    ) == 42)
    #expect(AudioStateRepo.storedTime(
        localObject: Double.infinity,
        localDouble: .infinity,
        cloudString: "42"
    ) == 42)
    #expect(AudioStateRepo.storedTime(
        localObject: -1.0,
        localDouble: -1,
        cloudString: "42"
    ) == 42)
    #expect(AudioStateRepo.storedTime(
        localObject: nil,
        localDouble: 0,
        cloudString: "inf"
    ) == nil)
    #expect(AudioStateRepo.storedTime(
        localObject: nil,
        localDouble: 0,
        cloudString: "-1"
    ) == nil)
}

@Test func audioTimesAreNormalizedBeforeStorage() {
    #expect(AudioStateRepo.normalizedTimeForStorage(.nan) == 0)
    #expect(AudioStateRepo.normalizedTimeForStorage(.infinity) == 0)
    #expect(AudioStateRepo.normalizedTimeForStorage(-1) == 0)
    #expect(AudioStateRepo.normalizedTimeForStorage(0) == 0)
    #expect(AudioStateRepo.normalizedTimeForStorage(42) == 42)
}

@Test func invalidLocalAudioPlayModeFallsBackToCloudMode() {
    #expect(AudioStateRepo.resolvedPlayMode(
        localRawValue: PlaybackMode.loop.rawValue,
        cloudRawValue: PlaybackMode.shuffle.rawValue
    ) == .loop)
    #expect(AudioStateRepo.resolvedPlayMode(
        localRawValue: "legacy-corrupt-mode",
        cloudRawValue: PlaybackMode.shuffle.rawValue
    ) == .shuffle)
    #expect(AudioStateRepo.resolvedPlayMode(
        localRawValue: "legacy-corrupt-mode",
        cloudRawValue: "also-corrupt"
    ) == nil)
}

@Test func differentCurrentAudioURLResetsGlobalRestoreTime() {
    let oldURL = URL(fileURLWithPath: "/tmp/audio/track-01.mp3")
    let newURL = URL(fileURLWithPath: "/tmp/audio/track-02.mp3")

    #expect(AudioProgressPersistencePolicy.shouldResetGlobalTimeWhenCurrentURLChanges(from: oldURL, to: newURL))
    #expect(AudioProgressPersistencePolicy.shouldResetGlobalTimeWhenCurrentURLChanges(from: oldURL, to: nil))
    #expect(!AudioProgressPersistencePolicy.shouldResetGlobalTimeWhenCurrentURLChanges(from: oldURL, to: oldURL))
}

@Test func symlinkedCurrentAudioURLDoesNotResetGlobalRestoreTime() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
    let realFolder = root.appendingPathComponent("real-audio", isDirectory: true)
    let linkedFolder = root.appendingPathComponent("linked-audio", isDirectory: true)
    defer {
        try? FileManager.default.removeItem(at: root)
    }

    try FileManager.default.createDirectory(at: realFolder, withIntermediateDirectories: true)
    try FileManager.default.createSymbolicLink(at: linkedFolder, withDestinationURL: realFolder)
    let realTrack = realFolder.appendingPathComponent("track-01.mp3")
    let linkedTrack = linkedFolder.appendingPathComponent("track-01.mp3")
    try Data("audio".utf8).write(to: realTrack)

    #expect(!AudioProgressPersistencePolicy.shouldResetGlobalTimeWhenCurrentURLChanges(
        from: linkedTrack,
        to: realTrack
    ))
}

@Test func distinctDanglingSymlinkCurrentAudioURLResetsGlobalRestoreTime() throws {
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

    #expect(AudioProgressPersistencePolicy.shouldResetGlobalTimeWhenCurrentURLChanges(
        from: firstLink,
        to: secondLink
    ))
}

@Test func invalidRestoredAudioURLShouldClearCurrentAudio() {
    let url = URL(fileURLWithPath: "/tmp/audio/missing.mp3")

    #expect(AudioProgressPersistencePolicy.shouldClearRestoredCurrentURL(storedURL: url, isPlayable: false))
    #expect(!AudioProgressPersistencePolicy.shouldClearRestoredCurrentURL(storedURL: url, isPlayable: true))
    #expect(!AudioProgressPersistencePolicy.shouldClearRestoredCurrentURL(storedURL: nil, isPlayable: false))
    #expect(AudioProgressPersistencePolicy.shouldClearRestoredCurrentTime(storedURL: url, isPlayable: false))
    #expect(!AudioProgressPersistencePolicy.shouldClearRestoredCurrentTime(storedURL: url, isPlayable: true))
    #expect(!AudioProgressPersistencePolicy.shouldClearRestoredCurrentTime(storedURL: nil, isPlayable: false))
}

/// #142 回归：索引尚未完成扫描时，「不在索引且不在磁盘」也不能当作删除证据。
@Test func unconfirmedIndexDeletionKeepsRestoreState() {
    let url = URL(fileURLWithPath: "/tmp/audio/missing.mp3")

    #expect(!AudioProgressPersistencePolicy.shouldClearRestoredCurrentURL(
        storedURL: url,
        isPlayable: false,
        isIndexAuthoritative: false
    ))
    #expect(!AudioProgressPersistencePolicy.shouldClearRestoredCurrentTime(
        storedURL: url,
        isPlayable: false,
        isIndexAuthoritative: false
    ))
    #expect(AudioProgressPersistencePolicy.shouldClearRestoredCurrentURL(
        storedURL: url,
        isPlayable: false,
        isIndexAuthoritative: true
    ))
}

@Test func deletedStoredCurrentAudioShouldClearRestoreState() {
    let root = URL(fileURLWithPath: "/tmp/audio", isDirectory: true)
    let stored = root.appendingPathComponent("track-01.mp3")
    let deleted = root.appendingPathComponent("track-01.mp3")
    let other = root.appendingPathComponent("track-02.mp3")

    #expect(AudioProgressPersistencePolicy.shouldClearStoredCurrentAfterDelete(
        storedURL: stored,
        deletedURLs: [deleted]
    ))
    #expect(!AudioProgressPersistencePolicy.shouldClearStoredCurrentAfterDelete(
        storedURL: stored,
        deletedURLs: [other]
    ))
    #expect(!AudioProgressPersistencePolicy.shouldClearStoredCurrentAfterDelete(
        storedURL: nil,
        deletedURLs: [deleted]
    ))
}

@Test func symlinkedDeletedStoredCurrentAudioShouldClearRestoreState() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
    let realFolder = root.appendingPathComponent("real-audio", isDirectory: true)
    let linkedFolder = root.appendingPathComponent("linked-audio", isDirectory: true)
    defer {
        try? FileManager.default.removeItem(at: root)
    }

    try FileManager.default.createDirectory(at: realFolder, withIntermediateDirectories: true)
    try FileManager.default.createSymbolicLink(at: linkedFolder, withDestinationURL: realFolder)
    let realTrack = realFolder.appendingPathComponent("track-01.mp3")
    let linkedTrack = linkedFolder.appendingPathComponent("track-01.mp3")
    try Data("audio".utf8).write(to: realTrack)

    #expect(AudioProgressPersistencePolicy.shouldClearStoredCurrentAfterDelete(
        storedURL: linkedTrack,
        deletedURLs: [realTrack]
    ))
}

@Test func danglingSymlinkStoredCurrentAudioShouldClearRestoreState() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
    let missingTrack = root.appendingPathComponent("missing.mp3")
    let linkedTrack = root.appendingPathComponent("linked.mp3")
    defer {
        try? FileManager.default.removeItem(at: root)
    }

    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    try FileManager.default.createSymbolicLink(at: linkedTrack, withDestinationURL: missingTrack)

    #expect(AudioProgressPersistencePolicy.shouldClearStoredCurrentAfterDelete(
        storedURL: linkedTrack,
        deletedURLs: [linkedTrack]
    ))
}

@Test func distinctDanglingSymlinkDeletedAudioDoesNotClearRestoreState() throws {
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

    #expect(!AudioProgressPersistencePolicy.shouldClearStoredCurrentAfterDelete(
        storedURL: secondLink,
        deletedURLs: [firstLink]
    ))
}

@Test func restoreResultOnlyAppliesWhenCurrentAudioDidNotChange() {
    let starting = URL(fileURLWithPath: "/tmp/audio/track-01.mp3")
    let switched = URL(fileURLWithPath: "/tmp/audio/track-02.mp3")

    #expect(AudioProgressPersistencePolicy.shouldApplyRestoreResult(
        startingAsset: nil,
        currentAsset: nil
    ))
    #expect(AudioProgressPersistencePolicy.shouldApplyRestoreResult(
        startingAsset: starting,
        currentAsset: starting
    ))
    #expect(!AudioProgressPersistencePolicy.shouldApplyRestoreResult(
        startingAsset: nil,
        currentAsset: switched
    ))
    #expect(!AudioProgressPersistencePolicy.shouldApplyRestoreResult(
        startingAsset: starting,
        currentAsset: switched
    ))
}

@Test func staleAudioRestoreRequestDoesNotApplyAfterSceneChange() {
    #expect(AudioProgressPersistencePolicy.shouldApplyRestoreRequest(
        currentGeneration: 4,
        requestGeneration: 4,
        isSceneActive: true
    ))
    #expect(!AudioProgressPersistencePolicy.shouldApplyRestoreRequest(
        currentGeneration: 5,
        requestGeneration: 4,
        isSceneActive: true
    ))
    #expect(!AudioProgressPersistencePolicy.shouldApplyRestoreRequest(
        currentGeneration: 4,
        requestGeneration: 4,
        isSceneActive: false
    ))
}

@Test func restoreDoesNotReplayAlreadyLoadedAudio() {
    let restored = URL(fileURLWithPath: "/tmp/audio/track-01.mp3")
    let other = URL(fileURLWithPath: "/tmp/audio/track-02.mp3")

    #expect(!AudioProgressPersistencePolicy.shouldPlayRestoredAsset(
        restoredAsset: restored,
        currentAsset: restored
    ))
    #expect(AudioProgressPersistencePolicy.shouldPlayRestoredAsset(
        restoredAsset: restored,
        currentAsset: other
    ))
    #expect(AudioProgressPersistencePolicy.shouldPlayRestoredAsset(
        restoredAsset: restored,
        currentAsset: nil
    ))
}

@Test func restoreTreatsSymlinkedCurrentAudioAsAlreadyLoaded() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
    let realFolder = root.appendingPathComponent("real-audio", isDirectory: true)
    let linkedFolder = root.appendingPathComponent("linked-audio", isDirectory: true)
    defer {
        try? FileManager.default.removeItem(at: root)
    }

    try FileManager.default.createDirectory(at: realFolder, withIntermediateDirectories: true)
    try FileManager.default.createSymbolicLink(at: linkedFolder, withDestinationURL: realFolder)
    let realTrack = realFolder.appendingPathComponent("track-01.mp3")
    let linkedTrack = linkedFolder.appendingPathComponent("track-01.mp3")
    try Data("audio".utf8).write(to: realTrack)

    #expect(AudioProgressPersistencePolicy.shouldApplyRestoreResult(
        startingAsset: linkedTrack,
        currentAsset: realTrack
    ))
    #expect(!AudioProgressPersistencePolicy.shouldPlayRestoredAsset(
        restoredAsset: linkedTrack,
        currentAsset: realTrack
    ))
    #expect(AudioProgressPersistencePolicy.shouldApplyCurrentURLChange(
        requestedURL: linkedTrack,
        currentAsset: realTrack
    ))
    #expect(AudioProgressPersistencePolicy.shouldApplyWidgetMetadataResult(
        requestedAsset: linkedTrack,
        currentAsset: realTrack
    ))
}

@Test func restoreDoesNotTreatDistinctDanglingSymlinksAsCurrentAudio() throws {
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

    #expect(!AudioProgressPersistencePolicy.shouldApplyRestoreResult(
        startingAsset: firstLink,
        currentAsset: secondLink
    ))
    #expect(AudioProgressPersistencePolicy.shouldPlayRestoredAsset(
        restoredAsset: firstLink,
        currentAsset: secondLink
    ))
    #expect(!AudioProgressPersistencePolicy.shouldApplyCurrentURLChange(
        requestedURL: firstLink,
        currentAsset: secondLink
    ))
    #expect(!AudioProgressPersistencePolicy.shouldApplyWidgetMetadataResult(
        requestedAsset: firstLink,
        currentAsset: secondLink
    ))
}

@Test func staleWidgetClearDoesNotOverwriteNewAudio() {
    let current = URL(fileURLWithPath: "/tmp/audio/track-01.mp3")

    #expect(AudioProgressPersistencePolicy.shouldApplyWidgetClearResult(currentAsset: nil))
    #expect(!AudioProgressPersistencePolicy.shouldApplyWidgetClearResult(currentAsset: current))
}

@Test func staleCurrentAudioURLChangeDoesNotOverwriteNewTrack() {
    let requested = URL(fileURLWithPath: "/tmp/audio/track-01.mp3")
    let switched = URL(fileURLWithPath: "/tmp/audio/track-02.mp3")

    #expect(AudioProgressPersistencePolicy.shouldApplyCurrentURLChange(
        requestedURL: requested,
        currentAsset: requested
    ))
    #expect(!AudioProgressPersistencePolicy.shouldApplyCurrentURLChange(
        requestedURL: requested,
        currentAsset: switched
    ))
    #expect(!AudioProgressPersistencePolicy.shouldApplyCurrentURLChange(
        requestedURL: requested,
        currentAsset: nil
    ))
    #expect(AudioProgressPersistencePolicy.shouldApplyCurrentURLChange(
        requestedURL: nil,
        currentAsset: nil
    ))
}

@Test func staleCurrentAudioURLChangeDoesNotApplyAfterSceneInvalidation() {
    let requested = URL(fileURLWithPath: "/tmp/audio/track-01.mp3")

    #expect(AudioProgressPersistencePolicy.shouldApplyCurrentURLChange(
        requestedURL: requested,
        currentAsset: requested,
        currentGeneration: 1,
        requestGeneration: 1,
        isSceneActive: true
    ))
    #expect(!AudioProgressPersistencePolicy.shouldApplyCurrentURLChange(
        requestedURL: requested,
        currentAsset: requested,
        currentGeneration: 2,
        requestGeneration: 1,
        isSceneActive: true
    ))
    #expect(!AudioProgressPersistencePolicy.shouldApplyCurrentURLChange(
        requestedURL: requested,
        currentAsset: requested,
        currentGeneration: 1,
        requestGeneration: 1,
        isSceneActive: false
    ))
}

@Test func widgetMetadataResultOnlyAppliesToStillCurrentAudio() {
    let requested = URL(fileURLWithPath: "/tmp/audio/track-01.mp3")
    let switched = URL(fileURLWithPath: "/tmp/audio/track-02.mp3")

    #expect(AudioProgressPersistencePolicy.shouldApplyWidgetMetadataResult(
        requestedAsset: requested,
        currentAsset: requested
    ))
    #expect(!AudioProgressPersistencePolicy.shouldApplyWidgetMetadataResult(
        requestedAsset: requested,
        currentAsset: switched
    ))
    #expect(!AudioProgressPersistencePolicy.shouldApplyWidgetMetadataResult(
        requestedAsset: requested,
        currentAsset: nil
    ))
}

// MARK: - 恢复期间换曲（#48）

/// 挂起式播放能力：`play` 在测试显式恢复前不返回，用于复现
/// 「恢复请求回来时用户已换曲」的过期场景。
@MainActor
private final class SuspendingPlaybackProgressCapability: PlaybackProgressCapability {
    var currentURL: URL?
    var state: PlaybackStatus = .paused
    var currentTime: TimeInterval = 0
    var likedAssets: Set<URL> = []
    var playCallCount = 0
    var toggleCurrentLikeCount = 0

    private var pendingPlay: CheckedContinuation<Void, Never>?

    func seek(toTime time: TimeInterval) { currentTime = time }

    func play(_ url: URL, startTime: TimeInterval?) async {
        playCallCount += 1
        await withCheckedContinuation { pendingPlay = $0 }
    }

    func toggleCurrentLike() { toggleCurrentLikeCount += 1 }

    @discardableResult
    func addObserver(
        _ callback: @escaping (PlaybackProgressEvent) -> Void
    ) -> any PlaybackProgressObserverHandle {
        NoopProgressObserverHandle()
    }

    func resumePlay() {
        let continuation = pendingPlay
        pendingPlay = nil
        continuation?.resume()
    }
}

@MainActor
private final class NoopProgressObserverHandle: PlaybackProgressObserverHandle {
    func cancel() {}
}

@MainActor
private final class RestoreLibraryProbe: ProgressAudioLibraryCapability {
    private let urls: [URL]
    let indexAuthoritative: Bool

    init(urls: [URL], indexAuthoritative: Bool = false) {
        self.urls = urls
        self.indexAuthoritative = indexAuthoritative
    }

    var isAvailable: Bool { true }
    var isIndexAuthoritative: Bool { indexAuthoritative }

    func contains(_ url: URL) async -> Bool { urls.contains(url) }

    func allURLs(reason: String) async -> [URL] { urls }
}

@MainActor
struct AudioProgressRestoreFreshnessTests {
    /// #48 回归：恢复请求等待播放期间用户已换曲时，过期请求不得改动
    /// 新曲目的喜欢状态。
    @Test
    func staleRestoreDoesNotChangeLikedStateOfNewerTrack() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let restored = root.appendingPathComponent("restored.mp3")
        let switched = root.appendingPathComponent("switched.mp3")
        try Data("audio".utf8).write(to: restored)
        try Data("audio".utf8).write(to: switched)

        let suiteName = "AudioProgressRestoreFreshnessTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        let audioState = AudioStateRepo(
            preferences: PreferenceStore(
                defaults: defaults,
                cloud: InMemoryCloudKeyValueStore(initialValues: [:])
            )
        )
        audioState.storeCurrent(restored)

        let playback = SuspendingPlaybackProgressCapability()
        // 恢复目标的喜欢状态为「未喜欢」，而用户新选的曲目是「已喜欢」：
        // 一旦过期请求落到新曲目上，就会误触发一次 toggle。
        playback.likedAssets = [switched]
        let library = RestoreLibraryProbe(urls: [restored, switched])

        let viewModel = AudioProgressViewModel(
            audioScene: .music,
            playback: playback,
            library: library,
            audioLike: { nil },
            saveWidgetData: { _, _, _, _ in },
            audioState: audioState
        )

        viewModel.handleSceneChange(from: nil, to: .music)

        await DeterministicWait.expect(
            "恢复请求应已发起 play",
            timeout: 2.0
        ) { playback.playCallCount > 0 }

        // 播放尚未返回时用户切到另一首。
        playback.currentURL = switched
        playback.resumePlay()

        try await Task.sleep(for: .milliseconds(50))
        #expect(playback.toggleCurrentLikeCount == 0, "过期的恢复请求不得改动新曲目的喜欢状态")
    }
}

// MARK: - #142：索引未就绪不得清空续播点

/// 升级首启索引可能为空但文件仍在磁盘上。恢复逻辑必须把「索引未就绪」
/// 与「文件已删除」区分开，否则续播点会在第一次同步完成前被本地与 iCloud 双双清掉。
@MainActor
struct AudioProgressRestorePersistenceTests {
    private func makeState() throws -> AudioStateRepo {
        let suiteName = "AudioProgressRestorePersistenceTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        return AudioStateRepo(
            preferences: PreferenceStore(
                defaults: defaults,
                cloud: InMemoryCloudKeyValueStore(initialValues: [:])
            )
        )
    }

    private func makeViewModel(
        playback: SuspendingPlaybackProgressCapability,
        library: RestoreLibraryProbe,
        state: AudioStateRepo
    ) -> AudioProgressViewModel {
        AudioProgressViewModel(
            audioScene: .music,
            playback: playback,
            library: library,
            audioLike: { nil },
            saveWidgetData: { _, _, _, _ in },
            audioState: state
        )
    }

    /// 索引为空但文件在磁盘上 → 正常恢复（含曲目时间），续播点不被清除。
    @Test
    func emptyIndexRestoresPlayableStoredAudioWithoutClearing() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let url = root.appendingPathComponent("restored.mp3")
        try Data("audio".utf8).write(to: url)

        let state = try makeState()
        state.storeCurrent(url)
        state.storeCurrentTime(42)

        let playback = SuspendingPlaybackProgressCapability()
        let library = RestoreLibraryProbe(urls: [], indexAuthoritative: false)
        let viewModel = makeViewModel(playback: playback, library: library, state: state)

        viewModel.handleSceneChange(from: nil, to: .music)

        await DeterministicWait.expect("应在磁盘命中后发起恢复播放", timeout: 2.0) {
            playback.playCallCount > 0
        }

        #expect(state.getCurrent() == url)
        #expect(state.getCurrentTime() == 42)
        playback.resumePlay()
    }

    /// 文件缺失但索引从未完成扫描 → 保留续播点，等同步确认后再判定。
    @Test
    func missingFileBeforeFirstScanKeepsStoredRestoreState() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let url = root.appendingPathComponent("missing.mp3")

        let state = try makeState()
        state.storeCurrent(url)
        state.storeCurrentTime(30)

        let playback = SuspendingPlaybackProgressCapability()
        let library = RestoreLibraryProbe(urls: [], indexAuthoritative: false)
        let viewModel = makeViewModel(playback: playback, library: library, state: state)

        viewModel.handleSceneChange(from: nil, to: .music)
        try await Task.sleep(for: .milliseconds(50))

        #expect(playback.playCallCount == 0)
        #expect(state.getCurrent() == url)
        #expect(state.getCurrentTime() == 30)
    }

    /// 索引已完成扫描（确认空库）且文件不在磁盘 → 照旧清理续播点。
    @Test
    func missingFileAfterCompletedScanClearsRestoreState() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let url = root.appendingPathComponent("missing.mp3")

        let state = try makeState()
        state.storeCurrent(url)
        state.storeCurrentTime(30)

        let playback = SuspendingPlaybackProgressCapability()
        let library = RestoreLibraryProbe(urls: [], indexAuthoritative: true)
        let viewModel = makeViewModel(playback: playback, library: library, state: state)

        viewModel.handleSceneChange(from: nil, to: .music)

        await DeterministicWait.expect("扫描完成后应清理续播点", timeout: 2.0) {
            state.getCurrent() == nil
        }

        #expect(state.getCurrentTime() == 0)
    }
}

// MARK: - AudioStateRepo 存取 round-trip

/// `AudioStateRepo` 的持久化契约。
///
/// ## 隔离策略
///
/// 每个用例拿到一份**独立的** `UserDefaults` suite 与一份**内存版** iCloud
/// 键值库。因此不触碰开发者的真实偏好、不依赖设备是否登录 iCloud，
/// 用例之间互不干扰——**不需要 `.serialized`**（旧写法必须串行，
/// 是因为它写的是进程级全局状态）。
struct AudioStateRepoTests {
    /// 构造一份隔离的偏好存储。
    private func makePreferences(
        suiteName: String = "AudioStateRepoTests-\(UUID().uuidString)",
        cloudValues: [String: String] = [:]
    ) -> (preferences: PreferenceStore, cloud: InMemoryCloudKeyValueStore) {
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        let cloud = InMemoryCloudKeyValueStore(initialValues: cloudValues)
        return (PreferenceStore(defaults: defaults, cloud: cloud), cloud)
    }

    @Test
    func playModeRoundTrip() {
        let (preferences, _) = makePreferences()
        let repo = AudioStateRepo(preferences: preferences)

        repo.storePlayMode(PlaybackMode.shuffle.rawValue)
        #expect(repo.getPlayMode() == .shuffle)
    }

    @Test
    func currentURLRoundTripAndClear() {
        let (preferences, _) = makePreferences()
        let repo = AudioStateRepo(preferences: preferences)

        let url = URL(fileURLWithPath: "/tmp/state-repo.mp3")
        repo.storeCurrent(url)
        #expect(repo.getCurrent() == url)

        repo.storeCurrent(nil)
        #expect(repo.getCurrent() == nil)
    }

    @Test
    func currentTimeRoundTripAndNormalization() {
        let (preferences, _) = makePreferences()
        let repo = AudioStateRepo(preferences: preferences)

        repo.storeCurrentTime(123.5)
        #expect(repo.getCurrentTime() == 123.5)

        // 非法时间归一化为 0。
        #expect(AudioStateRepo.normalizedTimeForStorage(.nan) == 0)
        #expect(AudioStateRepo.normalizedTimeForStorage(-5) == 0)
        #expect(AudioStateRepo.normalizedTimeForStorage(8) == 8)
    }

    /// 写入必须同时落到本地与 iCloud 两个通道。
    @Test
    func storeWritesToBothLocalAndCloudChannels() {
        let (preferences, cloud) = makePreferences()
        let repo = AudioStateRepo(preferences: preferences)

        let url = URL(fileURLWithPath: "/tmp/state-repo.mp3")
        repo.storeCurrent(url)
        repo.storeCurrentTime(12.5)
        repo.storePlayMode(PlaybackMode.loop.rawValue)

        #expect(preferences.defaults.url(forKey: "AudioPluginCurrentAudioURL") == url)
        #expect(cloud.string(forKey: "AudioPluginCurrentAudioURL") == url.absoluteString)
        #expect(cloud.string(forKey: "AudioPluginCurrentAudioTime") == "12.5")
        #expect(cloud.string(forKey: "AudioPluginCurrentPlayMode") == PlaybackMode.loop.rawValue)
    }

    /// 本地缺失但 iCloud 有值时，读取回退到 iCloud 并回填本地。
    @Test
    func readFallsBackToCloudWhenLocalIsMissing() {
        let url = URL(fileURLWithPath: "/tmp/cloud.mp3")
        let (preferences, _) = makePreferences(
            cloudValues: ["AudioPluginCurrentAudioURL": url.absoluteString]
        )
        let repo = AudioStateRepo(preferences: preferences)

        #expect(repo.getCurrent() == url)
        #expect(preferences.defaults.url(forKey: "AudioPluginCurrentAudioURL") == url)
    }

    @Test
    func storedURLParsesSchemesAndPaths() {
        #expect(AudioStateRepo.storedURL(from: nil) == nil)
        #expect(AudioStateRepo.storedURL(from: "   ") == nil)
        #expect(AudioStateRepo.storedURL(from: "file:///tmp/a.mp3") == URL(fileURLWithPath: "/tmp/a.mp3"))
        #expect(AudioStateRepo.storedURL(from: "/tmp/b.mp3") == URL(fileURLWithPath: "/tmp/b.mp3"))
        #expect(AudioStateRepo.storedURL(from: "not-a-url") == nil)
    }

    @Test
    func resolvedPlayModePrefersLocalOverCloud() {
        #expect(AudioStateRepo.resolvedPlayMode(localRawValue: "loop", cloudRawValue: nil) == .loop)
        #expect(AudioStateRepo.resolvedPlayMode(localRawValue: nil, cloudRawValue: "shuffle") == .shuffle)
        #expect(AudioStateRepo.resolvedPlayMode(localRawValue: "loop", cloudRawValue: "shuffle") == .loop)
        #expect(AudioStateRepo.resolvedPlayMode(localRawValue: "bogus", cloudRawValue: "bogus2") == nil)
    }
}
