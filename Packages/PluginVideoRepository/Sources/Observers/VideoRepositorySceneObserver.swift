import ProviderScene
import ProviderDocsView
import KernelCore

/// 视频仓库场景观察者：订阅场景能力，驱动仓库 UI 在非视频场景时隐藏。
///
/// 当场景切离「视频库」时，撤回 `VideoRepositoryAboutView` 等文档条目；
/// 切回视频场景时重新登记。
@MainActor
final class VideoRepositorySceneObserver {
    private weak var kernel: KernelCoreContainer?
    private weak var docs: (any DocsViewProviding)?
    private var handle: (any SceneProvidingObserverHandle)?
    private let pluginID: String

    init(kernel: KernelCoreContainer, pluginID: String) {
        self.kernel = kernel
        self.pluginID = pluginID
        self.docs = kernel.resolveProvider((any DocsViewProviding).self)
        installSceneObservation()
    }

    private func installSceneObservation() {
        guard let scene = kernel?.resolveProvider((any SceneProviding).self) else { return }
        applyScene(scene.currentScene)

        handle = scene.addObserver { [weak self] event in
            guard case let .selectionChanged(newScene) = event else { return }
            self?.applyScene(newScene)
        }
    }

    private func applyScene(_ scene: AppScene?) {
        guard let docs else { return }

        // 先移除已有条目
        docs.removeEntries(id: pluginID)

        // 仅在视频场景时重新登记
        guard scene == .videos else { return }
        docs.addAbout(DocsEntry(id: pluginID, name: "Video Repository") {
            VideoRepositoryAboutView()
        })
    }

    func cancel() {
        handle?.cancel()
        handle = nil
    }
}
