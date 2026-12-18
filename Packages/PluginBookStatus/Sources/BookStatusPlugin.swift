import Combine
import KernelCore
import MagicKit
import OSLog
import ProviderBook
import ProviderControlView
import ProviderDocsView
import ProviderPlayback
import ProviderPlugin
import ProviderScene
import SwiftUI

/// 有声书状态插件：在控制区插槽里显示 iCloud 载入横幅与「继续收听」卡。
///
/// 只订阅「场景 + 播放状态 + 书库」，不接管播放引擎；音乐场景下插槽始终休眠。
/// 载入横幅优先于继续收听卡；继续收听卡只在未播放/暂停时出现，避免盖住进度条。
@MainActor
public final class BookStatusPlugin: AsyncSuperPlugin, SuperLog {
    public let id = "com.coffic.cisum.plugin.book-status"

    nonisolated static let verbose = false

    public static let shared = BookStatusPlugin()
    public let order = BookStatusPluginInfo.order
    public let iconName = BookStatusPluginInfo.iconName
    public let metadata = PluginMetadata(
        id: "com.coffic.cisum.plugin.book-status",
        name: BookStatusPluginInfo.title,
        description: BookStatusPluginInfo.description,
        version: "1.0.0",
        category: .feature,
        stage: .stable,
        policy: .alwaysOn,
        permissions: []
    )

    nonisolated(unsafe) private weak var kernel: KernelCoreContainer?
    nonisolated(unsafe) private var loadingViewModel: BookLoadingViewModel?
    nonisolated(unsafe) private var continueViewModel: BookContinueViewModel?
    nonisolated(unsafe) private var observer: BookStatusObserver?
    /// ViewModel 以 `weak` 持有能力，入口必须显式强持有。
    nonisolated(unsafe) private var playbackCapability: BookLoadingPlaybackCapabilityAdapter?
    nonisolated(unsafe) private var sceneCapability: BookLoadingSceneCapabilityAdapter?
    nonisolated(unsafe) private var libraryCapability: BookLoadingLibraryCapabilityAdapter?
    nonisolated(unsafe) private weak var controlProvider: (any ControlViewProviding)?
    nonisolated(unsafe) private var loadingSlot: ControlLoadingSlot?
    nonisolated(unsafe) private var activation: AnyCancellable?

    @MainActor
    public func onRegister(kernel: KernelCoreContainer) throws {
        if Self.verbose { os_log("\(Self.t)🔌 onRegister") }
        if let docs = kernel.resolveProvider((any DocsViewProviding).self) {
            docs.addAbout(DocsEntry(id: self.id, name: metadata.name) { BookStatusAboutView() })
            docs.addManual(DocsEntry(id: self.id, name: metadata.name) { BookStatusManualView() })
        }
    }

    @MainActor
    public func onBootAsync(kernel: KernelCoreContainer) async throws {
        self.kernel = kernel
        // 跨插件 Provider（Scene / Playback / ControlView）在 onReady 中解析。
    }

    @MainActor
    public func onReadyAsync(kernel: KernelCoreContainer) async throws {
        self.kernel = kernel
        installState(kernel: kernel)
    }

    @MainActor
    public func onEnable(kernel: KernelCoreContainer) async throws {
        self.kernel = kernel
        installState(kernel: kernel)
    }

    @MainActor
    public func onDisable(kernel: KernelCoreContainer) async throws {
        teardownState()
    }

    @MainActor
    public func onShutdownAsync(kernel: KernelCoreContainer) async throws {
        teardownState()
        self.kernel = nil
    }

    // MARK: - State assembly

    @MainActor
    private func installState(kernel: KernelCoreContainer) {
        guard loadingViewModel == nil else { return }
        guard let scene = kernel.resolveProvider((any SceneProviding).self),
              let playback = kernel.resolveProvider((any PlaybackProviding).self) else { return }

        let playbackCapability = BookLoadingPlaybackCapabilityAdapter(playback: playback)
        let sceneCapability = BookLoadingSceneCapabilityAdapter(scene: scene)
        let libraryCapability = BookLoadingLibraryCapabilityAdapter { @MainActor [weak self] in
            self?.kernel?.resolveProvider((any BookDatabaseProviding).self)
        }
        self.playbackCapability = playbackCapability
        self.sceneCapability = sceneCapability
        self.libraryCapability = libraryCapability

        let loadingViewModel = BookLoadingViewModel(
            playback: playbackCapability,
            scene: scene.currentScene,
            library: libraryCapability
        )
        let continueViewModel = BookContinueViewModel(
            playback: playbackCapability,
            scene: scene.currentScene,
            library: libraryCapability
        )
        self.loadingViewModel = loadingViewModel
        self.continueViewModel = continueViewModel
        observer = BookStatusObserver(
            scene: sceneCapability,
            playback: playbackCapability,
            library: libraryCapability,
            loadingViewModel: loadingViewModel,
            continueViewModel: continueViewModel
        )

        installSlot(
            control: kernel.resolveProvider((any ControlViewProviding).self),
            loadingViewModel: loadingViewModel,
            continueViewModel: continueViewModel
        )
    }

    /// 把状态内容装进控制区插槽，并让插槽的激活态跟随横幅模式或继续收听卡可见性。
    @MainActor
    private func installSlot(
        control: (any ControlViewProviding)?,
        loadingViewModel: BookLoadingViewModel,
        continueViewModel: BookContinueViewModel
    ) {
        guard let control else { return }
        controlProvider = control

        let slot = ControlLoadingSlot(
            view: AnyView(BookStatusSlotView(
                loadingViewModel: loadingViewModel,
                continueViewModel: continueViewModel,
                library: libraryCapability
            )),
            isActive: loadingViewModel.mode != .hidden || continueViewModel.isVisible
        )
        loadingSlot = slot
        control.setLoadingSlot(slot)

        let loadingActive = loadingViewModel.$mode
            .map { $0 != .hidden }
            .removeDuplicates()
        let continueActive = continueViewModel.$isVisible
            .removeDuplicates()

        activation = loadingActive
            .combineLatest(continueActive)
            .map { $0 || $1 }
            .removeDuplicates()
            .sink { [weak slot] isActive in
                slot?.isActive = isActive
            }
    }

    @MainActor
    private func teardownState() {
        activation?.cancel()
        activation = nil
        observer?.cancel()
        observer = nil

        loadingViewModel?.stop()
        continueViewModel?.stop()
        loadingSlot?.isActive = false
        controlProvider?.setLoadingSlot(nil)
        loadingSlot = nil
        controlProvider = nil

        loadingViewModel = nil
        continueViewModel = nil
        playbackCapability = nil
        sceneCapability = nil
        libraryCapability = nil
    }
}
