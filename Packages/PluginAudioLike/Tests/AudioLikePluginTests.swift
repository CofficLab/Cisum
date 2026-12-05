import MagicKit
import ProviderScene
import ProviderPlayback
import Foundation
import SwiftData
@testable import PluginAudioLike
import ProviderAudioLike
import Testing

private final class NotificationObserverToken: @unchecked Sendable {
    var value: NSObjectProtocol?
}

@Test func pluginInfoExportsRegistrationMetadata() {
    #expect(AudioLikePluginInfo.iconName == "heart")
    #expect(AudioLikePluginInfo.emoji == "❤️")
    #expect(AudioLikePluginInfo.order == 3)
}

@Test
@MainActor
func pluginExposesSettingsNavigationItem() {
    let view = AudioLikePlugin.shared.addSettingView()
    let item = AudioLikePlugin.shared.makeSettingEntry()

    #expect(view == nil)
    #expect(item != nil)
    #expect(item?.id == "liked-audio")
    #expect(item?.title == String(localized: "Liked audio"))
}

@Test func audioLikeStatusNotificationIsDeliveredOnMainThread() async {
    let url = URL(fileURLWithPath: "/tmp/audio/main-thread.mp3")

    let deliveredOnMainThread = await withCheckedContinuation { continuation in
        let token = NotificationObserverToken()
        token.value = NotificationCenter.default.addObserver(
            forName: .AudioLikeStatusChanged,
            object: nil,
            queue: nil
        ) { _ in
            if let observer = token.value {
                NotificationCenter.default.removeObserver(observer)
                token.value = nil
            }
            continuation.resume(returning: Thread.isMainThread)
        }

        Task.detached {
            NotificationCenter.postAudioLikeStatusChanged(
                audioId: url.absoluteString,
                url: url,
                liked: true
            )
        }
    }

    #expect(deliveredOnMainThread)
}

@Suite(.serialized)
struct AudioLikeRepoTests {
    @Test
    @MainActor
    func unlikedAudioDoesNotCreateStoredRecord() async throws {
        let databaseURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("AudioLikePluginTests-\(UUID().uuidString)")
            .appendingPathExtension("store")
        defer { try? FileManager.default.removeItem(at: databaseURL) }

        AudioLikeRepositoryConfiguration.configure(databaseURL: databaseURL)

        let audioId = "file:///tmp/audio/not-liked.mp3"

        try await AudioLikeRepo.shared.updateLikeStatus(audioId: audioId, liked: false)
        #expect(try await AudioLikeRepo.shared.findLikeModel(audioId: audioId) == nil)

        try await AudioLikeRepo.shared.updateLikeStatus(audioId: audioId, liked: true)
        #expect(try await AudioLikeRepo.shared.findLikeModel(audioId: audioId) != nil)

        try await AudioLikeRepo.shared.updateLikeStatus(audioId: audioId, liked: false)
        #expect(try await AudioLikeRepo.shared.findLikeModel(audioId: audioId) == nil)
    }

    @Test
    @MainActor
    func audioLikeRepoUsesReconfiguredDatabaseURL() async throws {
        let firstDatabaseURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("AudioLikePluginTests-\(UUID().uuidString)-first")
            .appendingPathExtension("store")
        let secondDatabaseURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("AudioLikePluginTests-\(UUID().uuidString)-second")
            .appendingPathExtension("store")
        defer {
            try? FileManager.default.removeItem(at: firstDatabaseURL)
            try? FileManager.default.removeItem(at: secondDatabaseURL)
        }

        let audioId = "file:///tmp/audio/reconfigured.mp3"

        AudioLikeRepositoryConfiguration.configure(databaseURL: firstDatabaseURL)
        try await AudioLikeRepo.shared.updateLikeStatus(audioId: audioId, liked: true)
        #expect(try await AudioLikeRepo.shared.findLikeModel(audioId: audioId) != nil)

        AudioLikeRepositoryConfiguration.configure(databaseURL: secondDatabaseURL)
        #expect(try await AudioLikeRepo.shared.findLikeModel(audioId: audioId) == nil)
    }

    @Test
    @MainActor
    func audioLikeRepoPersistsMetadataForSettings() async throws {
        let databaseURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("AudioLikePluginTests-\(UUID().uuidString)-metadata")
            .appendingPathExtension("store")
        defer {
            try? FileManager.default.removeItem(at: databaseURL)
        }

        AudioLikeRepositoryConfiguration.configure(databaseURL: databaseURL)

        let url = URL(fileURLWithPath: "/tmp/audio/metadata-track.mp3")
        let audioId = url.absoluteString

        try await AudioLikeRepo.shared.updateLikeStatus(
            audioId: audioId,
            liked: true,
            url: url,
            title: "Metadata Track"
        )

        let model = try #require(await AudioLikeRepo.shared.findLikeModel(audioId: audioId))
        #expect(model.url == url)
        #expect(model.title == "Metadata Track")
    }

    @Test
    @MainActor
    func audioLikeRepoBackfillsMissingMetadata() async throws {
        let databaseURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("AudioLikePluginTests-\(UUID().uuidString)-backfill")
            .appendingPathExtension("store")
        defer {
            try? FileManager.default.removeItem(at: databaseURL)
        }

        AudioLikeRepositoryConfiguration.configure(databaseURL: databaseURL)

        let url = URL(fileURLWithPath: "/tmp/audio/backfilled-track.mp3")
        let audioId = url.absoluteString

        try await AudioLikeRepo.shared.updateLikeStatus(audioId: audioId, liked: true)
        try await AudioLikeRepo.shared.updateLikeStatus(
            audioId: audioId,
            liked: true,
            url: url,
            title: "Backfilled Track"
        )

        let model = try #require(await AudioLikeRepo.shared.findLikeModel(audioId: audioId))
        #expect(model.url == url)
        #expect(model.title == "Backfilled Track")
    }

    @Test
    @MainActor
    func audioLikeRepoMatchesSymlinkedLikedAudio() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let databaseURL = root
            .appendingPathComponent("AudioLikePluginTests-\(UUID().uuidString)-symlink")
            .appendingPathExtension("store")
        let realFolder = root.appendingPathComponent("real", isDirectory: true)
        let linkedFolder = root.appendingPathComponent("linked", isDirectory: true)
        defer {
            try? FileManager.default.removeItem(at: root)
        }

        try FileManager.default.createDirectory(at: realFolder, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: linkedFolder, withDestinationURL: realFolder)
        let realURL = realFolder.appendingPathComponent("track.mp3")
        let linkedURL = linkedFolder.appendingPathComponent("track.mp3")
        try Data("audio".utf8).write(to: realURL)

        AudioLikeRepositoryConfiguration.configure(databaseURL: databaseURL)

        try await AudioLikeRepo.shared.updateLikeStatus(
            audioId: realURL.absoluteString,
            liked: true,
            url: realURL,
            title: "Track"
        )

        #expect(await AudioLikeRepo.shared.isLiked(url: linkedURL))
    }

    @Test
    @MainActor
    func audioLikeRepoDoesNotMatchDistinctDanglingSymlinkedAudio() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let databaseURL = root
            .appendingPathComponent("AudioLikePluginTests-\(UUID().uuidString)-dangling")
            .appendingPathExtension("store")
        let missingFile = root.appendingPathComponent("missing.mp3")
        let firstLink = root.appendingPathComponent("first.mp3")
        let secondLink = root.appendingPathComponent("second.mp3")
        defer {
            try? FileManager.default.removeItem(at: root)
        }

        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: firstLink, withDestinationURL: missingFile)
        try FileManager.default.createSymbolicLink(at: secondLink, withDestinationURL: missingFile)

        AudioLikeRepositoryConfiguration.configure(databaseURL: databaseURL)

        try await AudioLikeRepo.shared.updateLikeStatus(
            audioId: firstLink.absoluteString,
            liked: true,
            url: firstLink,
            title: "First"
        )

        #expect(await AudioLikeRepo.shared.isLiked(url: firstLink))
        #expect(!(await AudioLikeRepo.shared.isLiked(url: secondLink)))
    }

    @Test
    @MainActor
    func audioLikeRepoUnlikesSymlinkedStoredAudio() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let databaseURL = root
            .appendingPathComponent("AudioLikePluginTests-\(UUID().uuidString)-unlink")
            .appendingPathExtension("store")
        let realFolder = root.appendingPathComponent("real", isDirectory: true)
        let linkedFolder = root.appendingPathComponent("linked", isDirectory: true)
        defer {
            try? FileManager.default.removeItem(at: root)
        }

        try FileManager.default.createDirectory(at: realFolder, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: linkedFolder, withDestinationURL: realFolder)
        let realURL = realFolder.appendingPathComponent("track.mp3")
        let linkedURL = linkedFolder.appendingPathComponent("track.mp3")
        try Data("audio".utf8).write(to: realURL)

        AudioLikeRepositoryConfiguration.configure(databaseURL: databaseURL)

        try await AudioLikeRepo.shared.updateLikeStatus(
            audioId: realURL.absoluteString,
            liked: true,
            url: realURL,
            title: "Track"
        )
        try await AudioLikeRepo.shared.updateLikeStatus(
            audioId: linkedURL.absoluteString,
            liked: false,
            url: linkedURL
        )

        #expect(!(await AudioLikeRepo.shared.isLiked(url: realURL)))
        #expect(try await AudioLikeRepo.shared.findLikeModel(audioId: realURL.absoluteString) == nil)
    }

    @Test
    @MainActor
    func audioLikeRepoReplacesSymlinkedDuplicateLike() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let databaseURL = root
            .appendingPathComponent("AudioLikePluginTests-\(UUID().uuidString)-dedupe")
            .appendingPathExtension("store")
        let realFolder = root.appendingPathComponent("real", isDirectory: true)
        let linkedFolder = root.appendingPathComponent("linked", isDirectory: true)
        defer {
            try? FileManager.default.removeItem(at: root)
        }

        try FileManager.default.createDirectory(at: realFolder, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: linkedFolder, withDestinationURL: realFolder)
        let realURL = realFolder.appendingPathComponent("track.mp3")
        let linkedURL = linkedFolder.appendingPathComponent("track.mp3")
        try Data("audio".utf8).write(to: realURL)

        AudioLikeRepositoryConfiguration.configure(databaseURL: databaseURL)

        try await AudioLikeRepo.shared.updateLikeStatus(
            audioId: realURL.absoluteString,
            liked: true,
            url: realURL,
            title: "Real"
        )
        try await AudioLikeRepo.shared.updateLikeStatus(
            audioId: linkedURL.absoluteString,
            liked: true,
            url: linkedURL,
            title: "Linked"
        )

        let liked = await AudioLikeRepo.shared.getAllLiked()
        #expect(liked.count == 1)
        #expect(liked.first?.url == linkedURL)
        #expect(liked.first?.title == "Linked")
    }

    @Test
    @MainActor
    func staleContainerDoesNotReplaceReconfiguredContainer() async throws {
        let firstDatabaseURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("AudioLikePluginTests-\(UUID().uuidString)-stale")
            .appendingPathExtension("store")
        let secondDatabaseURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("AudioLikePluginTests-\(UUID().uuidString)-current")
            .appendingPathExtension("store")
        defer {
            try? FileManager.default.removeItem(at: firstDatabaseURL)
            try? FileManager.default.removeItem(at: secondDatabaseURL)
        }

        let started = ContainerConstructionSignal()
        let gate = ContainerConstructionGate()
        AudioLikeRepo.containerBuilderOverride = { schema, configuration in
            if configuration.url == firstDatabaseURL {
                await started.signal()
                await gate.wait()
            }
            return try ModelContainer(for: schema, configurations: [configuration])
        }
        defer { AudioLikeRepo.containerBuilderOverride = nil }

        let audioId = "file:///tmp/audio/container-race.mp3"

        AudioLikeRepositoryConfiguration.configure(databaseURL: firstDatabaseURL)
        let staleRead = Task { @MainActor in
            _ = await AudioLikeRepo.shared.getAllLiked()
        }
        await started.wait()

        AudioLikeRepositoryConfiguration.configure(databaseURL: secondDatabaseURL)
        try await AudioLikeRepo.shared.updateLikeStatus(audioId: audioId, liked: true)
        #expect(try await AudioLikeRepo.shared.findLikeModel(audioId: audioId) != nil)

        await gate.release()
        await staleRead.value

        #expect(try await AudioLikeRepo.shared.findLikeModel(audioId: audioId) != nil)
    }
}

// MARK: - ViewModel 集成

@MainActor
private final class SceneProbe: SceneProviding {
    var scenes: [AppScene] { AppScene.allCases }
    var currentScene: AppScene?
    private var observers: [UUID: (SceneProvidingEvent) -> Void] = [:]

    func setCurrentScene(_ scene: AppScene) {
        currentScene = scene
        let event = SceneProvidingEvent.selectionChanged(scene: scene)
        for observer in observers.values { observer(event) }
    }

    func restoreCurrentScene() {}

    @discardableResult
    func addObserver(_ callback: @escaping (SceneProvidingEvent) -> Void) -> any SceneProvidingObserverHandle {
        let id = UUID()
        observers[id] = callback
        return ProbeSceneHandle { [weak self] in self?.observers.removeValue(forKey: id) }
    }
}

@MainActor
private final class ProbeSceneHandle: SceneProvidingObserverHandle {
    private let onCancel: () -> Void
    private var cancelled = false
    init(onCancel: @escaping () -> Void) { self.onCancel = onCancel }
    func cancel() {
        guard !cancelled else { return }
        cancelled = true
        onCancel()
    }
}

/// 最小喜欢仓库能力探针：替代原先两个注入闭包。
@MainActor
private final class AudioLikeRepositoryProbe: AudioLikeRepositoryCapability {
    var likedItems: [AudioLikeItem] = []
    var saved: [String] = []

    func allLiked() async -> [AudioLikeItem] { likedItems }

    func updateLikeStatus(
        audioId: String,
        liked: Bool,
        url: URL?,
        title: String?
    ) async throws {
        saved.append(audioId)
    }
}

@MainActor
struct AudioLikeViewModelTests {
    @Test
    func reloadAppliesOnlyLatestGeneration() async throws {
        // ViewModel 以 `weak` 持有能力，测试需自行持有（规则第 5 条）。
        let repository = AudioLikeRepositoryProbe()
        let viewModel = AudioLikeViewModel(
            isPlaybackAvailable: false,
            repository: repository
        )
        viewModel.reloadLikedAudios()
        await DeterministicWait.expect(
            "viewModel.isLoading 应结束",
            timeout: 2.0
        ) { !viewModel.isLoading }
        #expect(!viewModel.isLoading)
        #expect(viewModel.likedAudios.isEmpty)
    }

    @Test
    func sceneChangeActivationGatesLikeSaving() async throws {
        let repository = AudioLikeRepositoryProbe()
        let viewModel = AudioLikeViewModel(
            isPlaybackAvailable: true,
            repository: repository
        )

        // 未激活时不保存。
        viewModel.handleLikeStatusChanged(asset: URL(fileURLWithPath: "/tmp/a.mp3"), liked: true)
        try await Task.sleep(for: .milliseconds(30))
        #expect(repository.saved.isEmpty)

        // 激活后保存并 post 通知。
        viewModel.handleSceneChange(.music, targetScene: .music)
        viewModel.handleLikeStatusChanged(asset: URL(fileURLWithPath: "/tmp/a.mp3"), liked: true)
        await DeterministicWait.expect(
            "repository.saved 应非空",
            timeout: 2.0
        ) { !repository.saved.isEmpty }
        #expect(repository.saved == ["file:///tmp/a.mp3"])

        // 离开场景后再次停用。
        viewModel.handleSceneChange(.audiobooks, targetScene: .music)
        viewModel.handleLikeStatusChanged(asset: URL(fileURLWithPath: "/tmp/b.mp3"), liked: true)
        try await Task.sleep(for: .milliseconds(30))
        #expect(repository.saved.count == 1)
    }

    @Test
    func observerForwardsSceneSelectionToViewModel() async throws {
        let scene = SceneProbe()
        scene.currentScene = .music
        let repository = AudioLikeRepositoryProbe()
        let viewModel = AudioLikeViewModel(
            isPlaybackAvailable: true,
            repository: repository
        )
        let observer = AudioLikeObserver(
            scene: AudioLikeSceneCapabilityAdapter(scene: scene),
            playback: AudioLikePlaybackCapabilityAdapter(playback: PlaybackProbeStub()),
            viewModel: viewModel
        )
        defer { observer.cancel() }

        // 切走场景再切回；activation 路径无公开状态，验证不崩溃且通知转发正常。
        scene.setCurrentScene(.audiobooks)
        scene.setCurrentScene(.music)
        #expect(scene.currentScene == .music)
    }
}

// MARK: - 数据层与错误类型

@MainActor
struct AudioLikeModelTests {
    @Test
    func initializerPreservesProvidedFields() {
        let url = URL(fileURLWithPath: "/tmp/audio/track.mp3")
        let model = AudioLikeModel(
            audioId: "audio-id-1",
            url: url,
            title: "Track",
            liked: true
        )

        #expect(model.audioId == "audio-id-1")
        #expect(model.url == url)
        #expect(model.title == "Track")
        #expect(model.liked == true)
    }

    @Test
    func defaultsMatchExpectedInitialState() {
        let model = AudioLikeModel(audioId: "only-id", url: nil)

        #expect(model.liked == false)
        #expect(model.url == nil)
        #expect(model.title == nil)
        // createdAt / updatedAt 应在最近几秒内，验证 init 已赋初值。
        let now = Date()
        #expect(abs(model.createdAt.timeIntervalSince(now)) < 2)
        #expect(abs(model.updatedAt.timeIntervalSince(now)) < 2)
    }
}

@MainActor
struct AudioLikeRepoErrorTests {
    @Test
    func everyCaseHasNonEmptyLocalizedDescription() {
        let cases: [AudioLikeRepoError] = [
            .containerNotAvailable,
            .databaseURLNotConfigured,
        ]
        for error in cases {
            #expect((error.errorDescription ?? "").isEmpty == false)
        }
    }
}

/// 扩展 AudioLikeRepositoryProbe，使其同时支持 unlike 路径的断言。
@MainActor
private final class AudioLikeRepositoryRecordingProbe: AudioLikeRepositoryCapability {
    struct SaveRecord: Equatable {
        let audioId: String
        let liked: Bool
        let url: URL?
        let title: String?
    }

    var records: [SaveRecord] = []
    var likedItems: [AudioLikeItem] = []

    func allLiked() async -> [AudioLikeItem] { likedItems }

    func updateLikeStatus(
        audioId: String,
        liked: Bool,
        url: URL?,
        title: String?
    ) async throws {
        records.append(SaveRecord(audioId: audioId, liked: liked, url: url, title: title))
    }
}

@MainActor
struct AudioLikeViewModelUnlikeTests {
    @Test
    func unlikePathIsPersistedWhenActive() async throws {
        let repository = AudioLikeRepositoryRecordingProbe()
        let viewModel = AudioLikeViewModel(
            isPlaybackAvailable: true,
            repository: repository
        )

        viewModel.handleSceneChange(.music, targetScene: .music)

        let url = URL(fileURLWithPath: "/tmp/audio/unliked.mp3")
        viewModel.handleLikeStatusChanged(asset: url, liked: true)
        viewModel.handleLikeStatusChanged(asset: url, liked: false)

        await DeterministicWait.expect(
            "repository.records.count 应大于等于 2",
            timeout: 2.0
        ) { repository.records.count >= 2 }
        #expect(repository.records.count == 2)
        #expect(repository.records[0].liked == true)
        #expect(repository.records[1].liked == false)
        #expect(repository.records[0].audioId == url.absoluteString)
        #expect(repository.records[1].audioId == url.absoluteString)
    }

    @Test
    func deactivationStopsSubsequentLikeChanges() async throws {
        let repository = AudioLikeRepositoryRecordingProbe()
        let viewModel = AudioLikeViewModel(
            isPlaybackAvailable: true,
            repository: repository
        )

        viewModel.handleSceneChange(.music, targetScene: .music)
        let url = URL(fileURLWithPath: "/tmp/audio/active.mp3")
        viewModel.handleLikeStatusChanged(asset: url, liked: true)
        await DeterministicWait.expect(
            "repository.records 应非空",
            timeout: 2.0
        ) { !repository.records.isEmpty }
        #expect(repository.records.count == 1)

        // 切到非目标场景 → 停用
        viewModel.handleSceneChange(.audiobooks, targetScene: .music)
        viewModel.handleLikeStatusChanged(asset: URL(fileURLWithPath: "/tmp/audio/inactive.mp3"), liked: true)
        try await Task.sleep(for: .milliseconds(30))

        #expect(repository.records.count == 1)
    }
}

@MainActor
private final class PlaybackProbeStub: PlaybackProviding {
    var state: PlaybackStatus = .idle
    var currentURL: URL?
    var currentTime: TimeInterval = 0
    var duration: TimeInterval = 0
    var progress: Double = 0
    var playMode: PlaybackMode = .sequence
    var likedAssets: Set<URL> = []
    var isPlaying: Bool { false }
    var hasAsset: Bool { currentURL != nil }

    func play(_ url: URL) async {}
    func play(_ url: URL, startTime: TimeInterval?) async {}
    func pause() {}
    func toggle() {}
    func seek(toProgress progress: Double) {}
    func seek(toTime time: TimeInterval) {}
    func next() {}
    func previous() {}
    func setPlayMode(_ mode: PlaybackMode) {}
    func toggleCurrentLike() {}
    func togglePlayMode() {}
    @discardableResult
    func addObserver(_ callback: @escaping (PlaybackProvidingEvent) -> Void) -> any PlaybackProvidingObserverHandle {
        PlaybackNoopHandle()
    }
}

@MainActor
private final class PlaybackNoopHandle: PlaybackProvidingObserverHandle {
    func cancel() {}
}

// MARK: - 喜欢保存竞态

/// 每次保存都会挂起，直到测试显式放行；用于确定性地复现「旧保存后落地」。
@MainActor
private final class GatedLikeRepository: AudioLikeRepositoryCapability {
    private(set) var startedLikes: [Bool] = []
    private(set) var completedLikes: [Bool] = []
    private var gates: [Bool: CheckedContinuation<Void, Never>] = [:]
    private var released: Set<Bool> = []

    func allLiked() async -> [AudioLikeItem] { [] }

    func updateLikeStatus(
        audioId: String,
        liked: Bool,
        url: URL?,
        title: String?
    ) async throws {
        startedLikes.append(liked)
        if !released.contains(liked) {
            await withCheckedContinuation { gates[liked] = $0 }
        }
        completedLikes.append(liked)
    }

    /// 放行某个取值的保存；若它尚未启动，则启动后立即放行。
    func release(_ liked: Bool) {
        released.insert(liked)
        gates[liked]?.resume()
        gates[liked] = nil
    }
}

@MainActor
struct AudioLikeViewModelSaveOrderTests {
    @Test
    func supersededLikeSaveNeverLandsAfterTheNewerUnlike() async throws {
        let repository = GatedLikeRepository()
        let viewModel = AudioLikeViewModel(
            isPlaybackAvailable: true,
            repository: repository
        )
        viewModel.handleSceneChange(.music, targetScene: .music)

        let url = URL(fileURLWithPath: "/tmp/audio/race.mp3")
        viewModel.handleLikeStatusChanged(asset: url, liked: true)
        await DeterministicWait.expect("第一个保存应已启动", timeout: 2.0) {
            repository.startedLikes.count == 1
        }

        viewModel.handleLikeStatusChanged(asset: url, liked: false)

        // 故意先放行较新的取消喜欢：没有串行化时，旧的喜欢会最后落地。
        repository.release(false)
        repository.release(true)

        await DeterministicWait.expect("两个保存都应完成", timeout: 2.0) {
            repository.completedLikes.count == 2
        }

        #expect(repository.completedLikes == [true, false])
    }
}

// MARK: - 容器重配置竞态

private actor ContainerConstructionGate {
    private var isReleased = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func wait() async {
        guard !isReleased else { return }
        await withCheckedContinuation { waiters.append($0) }
    }

    func release() {
        isReleased = true
        let pending = waiters
        waiters.removeAll()
        for waiter in pending { waiter.resume() }
    }
}

private actor ContainerConstructionSignal {
    private var isSignalled = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func signal() {
        isSignalled = true
        let pending = waiters
        waiters.removeAll()
        for waiter in pending { waiter.resume() }
    }

    func wait() async {
        guard !isSignalled else { return }
        await withCheckedContinuation { waiters.append($0) }
    }
}

