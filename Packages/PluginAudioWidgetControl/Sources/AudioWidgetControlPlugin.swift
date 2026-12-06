import ProviderAudioNavigation
import ProviderDocsView
import ProviderPlayback
import LumiUI
import KernelCore
import ProviderPlugin
import KitAppEvents
import ProviderAudioLibrary
import SwiftUI
import MagicKit

@MainActor
public final class AudioWidgetControlPlugin: AsyncSuperPlugin, SuperLog {
    public let id = "com.coffic.cisum.plugin.audio-widget-control"

    nonisolated static let verbose = false

    public static let shared = AudioWidgetControlPlugin()
    public let order = 100
    public let iconName = AudioWidgetControlPluginInfo.iconName
    public let metadata = PluginMetadata(
        id: "com.coffic.cisum.plugin.audio-widget-control",
        name: AudioWidgetControlPluginInfo.title,
        description: AudioWidgetControlPluginInfo.description,
        version: "1.0.0",
        category: .feature,
        stage: .stable,
        // Widget 的命令监听与数据同步必须常驻：`.disabled` 会被内核在注册前
        // 过滤掉，Widget 按钮与小组件数据就永远没有接收方。
        policy: .alwaysOn,
        permissions: []
    )

    nonisolated(unsafe) private weak var kernel: KernelCoreContainer?
    nonisolated(unsafe) private var widgetViewModel: AudioWidgetControlViewModel?
    nonisolated(unsafe) private var widgetObserver: AudioWidgetCommandObserver?
    nonisolated(unsafe) private var widgetSync: AudioWidgetPlaybackSync?

    /// 本插件消费的能力 Adapter。ViewModel 以 `weak` 持有，故入口必须显式
    /// 强持有，否则能力会随装配调用返回而释放。
    nonisolated(unsafe) private var playbackCapability: WidgetPlaybackCapabilityAdapter?
    nonisolated(unsafe) private var navigationCapability: WidgetNavigationCapabilityAdapter?

    @MainActor
    public func onRegister(kernel: KernelCoreContainer) throws {
        if let docs = kernel.resolveProvider((any DocsViewProviding).self) {
            docs.addAbout(DocsEntry(id: self.id, name: metadata.name) { AudioWidgetControlPluginAboutView() })
            docs.addManual(DocsEntry(id: self.id, name: metadata.name) { AudioWidgetControlPluginManualView() })
        }
    }

    @MainActor
    public func onBootAsync(kernel: KernelCoreContainer) async throws {
        self.kernel = kernel
    }

    @MainActor
    public func onReadyAsync(kernel: KernelCoreContainer) async throws {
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

    public nonisolated var label: String { "widgetControl" }

    // MARK: - State assembly

    @MainActor
    private func installState(kernel: KernelCoreContainer?) {
        guard widgetViewModel == nil else { return }
        // 播放为硬依赖（Widget 控制无播放对象即无意义）；导航为软依赖，
        // 缺失时上一曲/下一曲命令静默放弃，不影响播放/暂停。
        let playback = WidgetPlaybackCapabilityAdapter(
            playback: kernel?.resolveProvider((any PlaybackProviding).self)
        )
        let navigation = WidgetNavigationCapabilityAdapter(
            navigation: kernel?.resolveProvider((any AudioTrackNavigationProviding).self)
        )
        playbackCapability = playback
        navigationCapability = navigation

        let viewModel = AudioWidgetControlViewModel(playback: playback, navigation: navigation)
        let observer = AudioWidgetCommandObserver(viewModel: viewModel)
        let sync = AudioWidgetPlaybackSync(
            playback: playback,
            saveWidgetData: { title, artist, isPlaying, coverArt in
                AudioWidgetDataHost.saveWidgetData(
                    title: title,
                    artist: artist,
                    isPlaying: isPlaying,
                    coverArt: coverArt
                )
            }
        )
        widgetViewModel = viewModel
        widgetObserver = observer
        widgetSync = sync
    }

    @MainActor
    private func teardownState() {
        widgetObserver?.cancel()
        widgetObserver = nil
        widgetSync?.cancel()
        widgetSync = nil
        widgetViewModel = nil
        playbackCapability = nil
        navigationCapability = nil
    }
}
